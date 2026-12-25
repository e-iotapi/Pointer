#!/usr/bin/env node
// Writes each screen's Flutter view, view model and sections from its design JSON
// (tools/figma/pull.mjs has the schema). `--check` fails when a generated file is missing,
// stale or orphaned. The output is laid out as `dart format` does, so `--check` needs no Dart.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DEVICES, isIdent, lintScreenDesign, perDevice, walk } from './pull.mjs';

const TOOL = 'tools/figma/codegen.mjs';
const SCREENS = 'tools/figma/design/screens';
const PKG = 'package:cgpa_calculator';
const WIDGETS = `${PKG}/shared/widgets`;
const SIZE = { Phone: 'compact', Tablet: 'medium', Desktop: 'expanded' };

// The kit widgets a design may place. `*` marks a required argument; `+name` is positional.
// `slots` maps a slot to 'one' or 'many'; `main` is the slot that loose children go into.
const KIT = {
  PageFrame: { file: 'page_header', slots: { header: 'one*', children: 'many*', bottom: 'one' }, main: 'children' },
  PageHeader: { file: 'page_header', args: { eyebrow: 'string*', title: 'string*', onBack: 'action', leading: 'bool', close: 'bool', back: 'bool' }, slots: { actions: 'many' } },
  AppCard: { file: 'app_card', args: { onTap: 'action' }, slots: { child: 'one*' }, main: 'child' },
  RowGroup: { file: 'row_group', slots: { children: 'many*' }, main: 'children' },
  StatCard: { file: 'stat_card', args: { label: 'string*', value: 'string*', caption: 'string', hero: 'bool', onTap: 'action', tapHint: 'string' } },
  CardRow: { file: 'card_row', args: { title: 'string*', subtitle: 'string', onTap: 'action' }, slots: { leading: 'one', trailing: 'one', titleBadge: 'one' } },
  NavRow: { file: 'nav_row', args: { icon: 'icon*', title: 'string*', subtitle: 'string', onTap: 'action', accent: 'bool' }, slots: { trailing: 'one' } },
  PillButton: { file: 'pill_button', args: { label: 'string*', onPressed: 'action*', icon: 'icon', selected: 'bool', expand: 'bool' } },
  CircleIconButton: { file: 'circle_icon_button', args: { icon: 'icon*', tooltip: 'string*', onPressed: 'action*', filled: 'bool', size: 'size' } },
  SectionLabel: { file: 'section_label', args: { '+text': 'string*' } },
  Note: { file: 'note', args: { '+text': 'string*' } },
  TextLink: { file: 'text_link', args: { '+text': 'string*', onTap: 'action*' } },
  SearchBox: { file: 'search_box', args: { controller: 'controller*', hint: 'string*', onChanged: 'changed' }, slots: { trailing: 'one' } },
  AppTextField: { file: 'app_text_field', args: { controller: 'controller*', label: 'string*', hint: 'string', number: 'bool', onChanged: 'changed', dense: 'bool' } },
  InkCard: { file: 'ink_card', args: { eyebrow: 'string*', text: 'string' }, slots: { children: 'many' }, main: 'children' },
};

const pascal = (s) => s.replace(/(?:^|_)([a-z0-9])/g, (_, c) => c.toUpperCase());
const upper = (s) => s[0].toUpperCase() + s.slice(1);
const quote = (s) => `'${String(s).replace(/[\\'$]/g, '\\$&').replace(/\r/g, '\\r').replace(/\n/g, '\\n')}'`;
const fail = (msg) => { throw new Error(msg); };

// ---------------------------------------------------------------------------------------------
// Layout, as dart format's tall style does it: a construct stays on one line when it fits in 80
// columns, else it splits one element per line.
const call = (head, args, open = '(', close = ')') => ({ k: 'call', head, args, open, close });
const list = (items) => call('', items.map((v) => [null, v]), '[', ']');

function flat(n) {
  if (typeof n === 'string') return n;
  if (n.k === 'call') {
    const args = n.args.map(([name, v]) => { const f = flat(v); return f === null ? null : name ? `${name}: ${f}` : f; });
    return args.includes(null) ? null : `${n.head}${n.open}${args.join(', ')}${n.close}`;
  }
  if (n.k === 'for' || n.k === 'arrow') {
    const f = flat(n.body);
    return f === null ? null : `${n.head} ${f}`;
  }
  return null;
}

export function print(n, indent = 0, prefix = '', suffix = '') {
  const pad = ' '.repeat(indent);
  const one = flat(n);
  const fits = (s) => s.length <= 80;
  if (one !== null && fits(pad + prefix + one + suffix)) return [pad + prefix + one + suffix];
  if (typeof n === 'string' || (n.k === 'call' && !n.args.length)) {
    const text = typeof n === 'string' ? n : one;
    const breakable = /(: |= |=> )$/.test(prefix);
    return breakable ? [pad + prefix.trimEnd(), `${pad}    ${text}${suffix}`] : [pad + prefix + text + suffix];
  }
  if (n.k === 'call') {
    return [
      pad + prefix + n.head + n.open,
      ...n.args.flatMap(([name, v]) => print(v, indent + 2, name ? `${name}: ` : '', ',')),
      pad + n.close + suffix,
    ];
  }
  if (n.k === 'for') return [pad + prefix + n.head, ...print(n.body, indent + 2, '', suffix)];
  if (n.k === 'arrow') {
    // A named argument drops below its name before the closure itself splits.
    if (prefix.endsWith(': ')) return [pad + prefix.trimEnd(), ...print(n, indent + 4, '', suffix)];
    const body = flat(n.body);
    // The whole body moves down when it fits there; else it splits after `=>`.
    if (body !== null && fits(`${pad}    ${body}${suffix}`)) return [`${pad}${prefix}${n.head}`, `${pad}    ${body}${suffix}`];
    return print(n.body, indent, `${prefix}${n.head} `, suffix);
  }
  if (n.k === 'block') {
    return [`${pad}${prefix}${n.head} {`, ...n.stmts.flatMap(([p, v, s]) => print(v, indent + 2, p, s)), `${pad}}${suffix}`];
  }
  return [
    `${pad}${prefix}switch (${n.subject}) {`,
    ...n.arms.flatMap(([pattern, v]) => print(v, indent + 2, `${pattern} => `, ',')),
    `${pad}}${suffix}`,
  ];
}

function dartFormat(src) {
  try {
    return execFileSync('dart', ['format', '--language-version=3.7', '--output=show', '--summary=none'], { input: src, encoding: 'utf8', stdio: ['pipe', 'pipe', 'ignore'] });
  } catch (e) {
    if (e.code === 'ENOENT') return src;
    throw e;
  }
}

// ---------------------------------------------------------------------------------------------
const header = (source, design) => `// GENERATED from ${source} by ${TOOL} — do not edit.\n// Figma ${design.fileKey} node ${design.nodeId}.\n`;

const dartType = (type, item) => (type.list ? `List<${item}>` : type);
const signature = (args = []) => (args.length ? `void Function(${args.join(', ')})` : 'VoidCallback');
function record(name, fields) {
  const type = call('', Object.entries(fields).map(([f, t]) => [null, `${t} ${f}`]), '({', '})');
  const head = `typedef ${name} =`;
  if (`${head} ${flat(type)};`.length > 80 && `    ${flat(type)};`.length <= 80) return [head, `    ${flat(type)};`];
  return print(type, 0, `${head} `, ';');
}

/** A class of final fields and a const constructor. */
function dataClass(head, name, fields, { key = false, doc } = {}) {
  const params = [...(key ? ['super.key'] : []), ...fields.map(([f]) => `required this.${f}`)];
  const ctor = params.length ? print(call(`const ${name}`, params.map((p) => [null, p]), '({', '})'), 2, '', ';') : [`  const ${name}();`];
  const open = `${head} {`;
  const lines = [
    ...(doc ? [`/// ${String(doc).replace(/[[\]\r\n]/g, ' ')}`] : []),
    ...(open.length <= 80 ? [open] : [head.slice(0, head.indexOf(' extends ')), `    ${head.slice(head.indexOf('extends '))} {`]),
    ...ctor,
  ];
  for (const [f, type] of fields) {
    const one = `  final ${type} ${f};`;
    const generic = /^List<(.*)>$/.exec(type)?.[1];
    if (one.length <= 80) lines.push(one);
    else if (generic && `  final ${type}`.length > 80) lines.push('  final List<', `    ${generic}`, '  >', `  ${f};`);
    else lines.push(`  final ${type}`, `  ${f};`);
  }
  lines.push('}');
  return lines;
}

/** What one builder method (a view state, a section) reads and imports. */
const scope = (design, fields, mode, run) => ({ design, fields, mode, run, tokens: run.tokens, item: null, imports: new Set(), palette: false, style: false, params: new Map() });

const param = (ctx, name, type, value) => {
  const had = ctx.params.get(name);
  if (had && had.type !== type) fail(`"${name}" is used as ${had.type} and as ${type}`);
  ctx.params.set(name, { type, value });
};

/** `{field}` in the current scope: [Dart expression, type]. */
function field(ctx, name) {
  const inItem = ctx.item && Object.hasOwn(ctx.item, name);
  const type = inItem ? ctx.item[name] : Object.hasOwn(ctx.fields, name) ? ctx.fields[name] : fail(`unknown field "${name}"`);
  if (inItem) return [`item.${name}`, type];
  if (ctx.mode === 'view') return [`v.${name}`, type];
  param(ctx, name, type, name);
  return [name, type];
}

function handle(ctx, name) {
  const h = ctx.design.handles.find((x) => x.name === name) ?? fail(`unknown handle "${name}"`);
  if (ctx.mode === 'view') return `handles.${name}`;
  param(ctx, name, h.type, name);
  return name;
}

function actionRef(ctx, spec, want) {
  const m = /^@(\w+)(?:\(([\w, ]*)\))?$/.exec(spec) ?? fail(`"${spec}" is not an action reference`);
  const action = ctx.design.actions.find((a) => a.name === m[1]) ?? fail(`unknown action "${m[1]}"`);
  const takes = action.args ?? [];
  let ref = `actions.${action.name}`;
  if (ctx.mode === 'section') { param(ctx, action.name, signature(takes), action.name); ref = action.name; }
  if (m[2] === undefined) {
    if (takes.join() !== want.join()) fail(`action "${action.name}" takes (${takes}), this needs (${want})`);
    return ref;
  }
  const passed = m[2].split(',').map((x) => x.trim()).filter(Boolean).map((x) => field(ctx, x));
  if (want.length || passed.map((p) => p[1]).join() !== takes.join()) fail(`action "${action.name}": arguments do not match`);
  return { k: 'arrow', head: '() =>', body: call(ref, passed.map((p) => [null, p[0]])) };
}

const FIELD = /^\{(\w+)\}$/;

/** A Dart expression for one component argument. */
function value(ctx, type, v, at) {
  const ref = typeof v === 'string' ? FIELD.exec(v) : null;
  if (type === 'string') {
    if (ref) {
      const [expr, t] = field(ctx, ref[1]);
      if (t === 'String') return expr;
      if (t.list || t === 'Widget') fail(`${at}: a ${t.list ? 'list' : 'widget'} is not text`);
      return /^\w+$/.test(expr) ? `'$${expr}'` : `'\${${expr}}'`;
    }
    return typeof v === 'string' ? quote(v) : fail(`${at}: not a string`);
  }
  if (type === 'bool') {
    if (ref) { const [expr, t] = field(ctx, ref[1]); return t === 'bool' ? expr : fail(`${at}: not a bool`); }
    return typeof v === 'boolean' ? String(v) : fail(`${at}: not a bool`);
  }
  if (type === 'size') {
    if (!Object.hasOwn(ctx.tokens?.sizes ?? {}, v)) fail(`${at}: "${v}" is not a sizes token`);
    ctx.imports.add(`${PKG}/shared/theme/tokens.dart`);
    return `Sizes.${v}`;
  }
  if (type === 'icon') return isSnakeName(v) ? `Icons.${v}_rounded` : fail(`${at}: icon "${v}" is not a Material icon name`);
  if (type === 'action') return actionRef(ctx, v, []);
  if (type === 'changed') return actionRef(ctx, v, ['String']);
  const name = /^\$(\w+)$/.exec(v)?.[1] ?? fail(`${at}: "${v}" is not a handle reference`);
  if (ctx.design.handles.find((h) => h.name === name)?.type !== 'TextEditingController') fail(`${at}: needs a TextEditingController`);
  return handle(ctx, name);
}
const isSnakeName = (v) => typeof v === 'string' && /^[a-z][a-z0-9_]*$/.test(v);

const space = (v) => (v === 0 ? '0' : `Space.${v}`);
function usesSpace(ctx, v) {
  if (v) ctx.imports.add(`${PKG}/shared/theme/tokens.dart`);
  return space(v);
}

function insets(ctx, pad) {
  const { left = 0, right = 0, top = 0, bottom = 0 } = { left: pad.x ?? pad.all, right: pad.x ?? pad.all, top: pad.y ?? pad.all, bottom: pad.y ?? pad.all, ...pad };
  if (left === right && top === bottom && left === top) return left ? call('const EdgeInsets.all', [[null, usesSpace(ctx, left)]]) : null;
  const named = (o) => Object.entries(o).filter(([, v]) => v).map(([k, v]) => [k, usesSpace(ctx, v)]);
  return left === right && top === bottom
    ? call('const EdgeInsets.symmetric', named({ horizontal: left, vertical: top }))
    : call('const EdgeInsets.only', named({ left, top, right, bottom }));
}

/** The elements of a children list; `parent` says how a child fills. */
function children(ctx, nodes, parent) {
  return nodes.map((n) => {
    // `when: "field"` shows the node only while that bool field is true.
    if (n.when !== undefined) {
      const [expr, type] = field(ctx, n.when);
      if (type !== 'bool') fail(`when: "${n.when}" is not a bool`);
      return { k: 'for', head: `if (${expr})`, body: children(ctx, [{ ...n, when: undefined }], parent)[0] };
    }
    if (n.t !== 'repeat') return placed(ctx, n, parent);
    const [expr, type] = field(ctx, n.field);
    if (!type.list) fail(`repeat: "${n.field}" is not a list`);
    if (ctx.item) fail('repeat inside a repeat is not supported');
    ctx.item = type.list;
    const body = placed(ctx, n.of, parent);
    const used = JSON.stringify(body).includes('item.');
    ctx.item = null;
    return { k: 'for', head: `for (final ${used ? 'item' : '_'} in ${expr})`, body };
  });
}

/** A child, wrapped for how it fills its parent. Sizes are never the frame's pixels. */
function placed(ctx, node, parent) {
  const expr = widget(ctx, node, parent);
  const fill = node.sizing ?? {};
  if (parent.dir === 'row' && !parent.wrap) {
    if (fill.w === 'fill') return call('Expanded', [['child', expr]]);
    return node.t === 'text' ? call('Flexible', [['child', expr]]) : expr;
  }
  if (parent.dir === 'col') {
    if (fill.h === 'fill' && !parent.scrolls) return call('Expanded', [['child', expr]]);
    if (fill.w === 'fill') return call('SizedBox', [['width', 'double.infinity'], ['child', expr]]);
  }
  return expr;
}

function frame(ctx, node, parent) {
  const scrolls = parent.scrolls ?? false;
  const kids = node.c ?? [];
  let expr;
  if (kids.length === 1 && !node.dir) expr = widget(ctx, kids[0], { scrolls });
  else if (node.wrap) {
    const args = [];
    if (node.gap) args.push(['spacing', usesSpace(ctx, node.gap)]);
    if (node.rowGap) args.push(['runSpacing', usesSpace(ctx, node.rowGap)]);
    args.push(['children', list(children(ctx, kids, { dir: node.dir, wrap: true, scrolls }))]);
    expr = call('Wrap', args);
  } else {
    const row = node.dir === 'row';
    const args = [];
    if (!row || node.sizing?.w !== 'fill') args.push(['mainAxisSize', 'MainAxisSize.min']);
    if (node.main) args.push(['mainAxisAlignment', `MainAxisAlignment.${node.main}`]);
    args.push(['crossAxisAlignment', `CrossAxisAlignment.${node.cross ?? 'start'}`]);
    if (node.gap) args.push(['spacing', usesSpace(ctx, node.gap)]);
    if (node.main && !row) args.shift(); // an aligned column needs the whole height
    args.push(['children', list(children(ctx, kids, { dir: row ? 'row' : 'col', scrolls }))]);
    expr = call(row ? 'Row' : 'Column', args);
  }
  const pad = node.pad && insets(ctx, node.pad);
  if (pad) expr = call('Padding', [['padding', pad], ['child', expr]]);
  if (node.fill || node.radius) {
    const decoration = [];
    if (node.fill) { ctx.palette = true; decoration.push(['color', `p.${node.fill}`]); }
    if (node.radius) { ctx.style = true; decoration.push(['borderRadius', call('BorderRadius.circular', [[null, `style.shape.${node.radius}`]])]); }
    expr = call('DecoratedBox', [['decoration', call('BoxDecoration', decoration)], ['child', expr]]);
  }
  return expr;
}

function component(ctx, node, parent) {
  const spec = KIT[node.comp] ?? fail(`"${node.comp}" has no generator rule: mark it code_owned`);
  ctx.imports.add(`${WIDGETS}/${spec.file}.dart`);
  const slots = {};
  for (const c of node.c ?? []) {
    const name = c.t === 'slot' ? c.slot : spec.main;
    if (!spec.slots?.[name]) fail(`${node.comp} has no slot "${name}"`);
    (slots[name] ??= []).push(...(c.t === 'slot' ? c.c ?? [] : [c]));
  }
  const args = [];
  const props = node.props ?? {};
  for (const [key, type] of Object.entries(spec.args ?? {})) {
    const name = key.replace('+', '');
    if (props[name] === undefined) {
      if (type.endsWith('*')) fail(`${node.comp}: "${name}" is required`);
      continue;
    }
    args.push([key.startsWith('+') ? null : name, value(ctx, type.replace('*', ''), props[name], `${node.comp}.${name}`)]);
  }
  for (const name of Object.keys(props)) if (!spec.args?.[name] && !spec.args?.[`+${name}`]) fail(`${node.comp} has no option "${name}"`);
  for (const [name, kind] of Object.entries(spec.slots ?? {})) {
    const nodes = slots[name];
    if (!nodes?.length) { if (kind.endsWith('*')) fail(`${node.comp}: slot "${name}" is empty`); continue; }
    const scrolls = parent.scrolls || node.comp === 'PageFrame';
    if (kind.startsWith('many')) {
      const sliverOk = node.comp === 'PageFrame';
      args.push([name, list(children(ctx, nodes, { scrolls, sliverOk, dir: node.comp === 'PageHeader' ? 'row' : undefined }))]);
    } else {
      if (nodes.some((n) => n.when !== undefined)) fail(`${node.comp}: "when" needs a list slot`);
      const only = nodes.length === 1 && nodes[0].t !== 'repeat' ? nodes[0] : { t: 'frame', dir: 'col', c: nodes };
      args.push([name, widget(ctx, only, { scrolls })]);
    }
  }
  return call(node.comp, args);
}

function codeOwned(ctx, node) {
  if (node.field !== undefined) {
    const [expr, type] = field(ctx, node.field);
    return type === 'Widget' ? expr : fail(`code_owned: "${node.field}" is not a Widget field`);
  }
  if (!/^[A-Z]\w*$/.test(node.widget)) fail(`code_owned: "${node.widget}" is not a class name`);
  if (!/^package:cgpa_calculator\/[\w/]+(\.g)?\.dart$/.test(node.import ?? '')) fail(`${node.widget}: import must be a package:cgpa_calculator path`);
  ctx.imports.add(node.import);
  const args = Object.entries(node.args ?? {}).map(([name, v]) => {
    if (!isIdent(name)) fail(`${node.widget}: "${name}" is not an argument name`);
    if (typeof v === 'boolean') return [name, String(v)];
    if (String(v).startsWith('@')) { const a = ctx.design.actions.find((x) => `@${x.name}` === v); return [name, actionRef(ctx, v, a?.args ?? [])]; }
    if (String(v).startsWith('$')) return [name, handle(ctx, String(v).slice(1))];
    const ref = FIELD.exec(v);
    return [name, ref ? field(ctx, ref[1])[0] : quote(v)];
  });
  return call(node.widget, args);
}

function sliver(ctx, node, parent) {
  if (!parent.sliverOk) fail('a sliver must be a direct child of PageFrame');
  ctx.imports.add(`${WIDGETS}/sliver_row_group.dart`);
  const [expr, type] = field(ctx, node.field);
  if (!type.list) fail(`sliver: "${node.field}" is not a list`);
  if (ctx.item) fail('a sliver inside a repeat is not supported');
  ctx.item = type.list;
  const body = widget(ctx, node.row, {});
  const used = JSON.stringify(body).includes('item.');
  ctx.item = null;
  const stmts = [...(used ? [['final item = ', `${expr}[i]`, ';']] : []), ['return ', body, ';']];
  return call('SliverRowGroup', [['count', `${expr}.length`], ['row', { k: 'block', head: '(context, i)', stmts }]]);
}

function widget(ctx, node, parent) {
  switch (node.t) {
    case 'frame': return frame(ctx, node, parent);
    case 'comp': return component(ctx, node, parent);
    case 'code_owned': return codeOwned(ctx, node);
    case 'sliver': return sliver(ctx, node, parent);
    case 'section': return section(ctx, node);
    case 'text': {
      ctx.style = true;
      let style = `style.text.${node.style}`;
      if (node.color) { ctx.palette = true; style = call(`${style}.copyWith`, [['color', `p.${node.color}`]]); }
      const args = [[null, node.field ? value(ctx, 'string', `{${node.field}}`, 'text') : quote(node.text)], ['style', style]];
      if (node.maxLines) args.push(['maxLines', String(Number(node.maxLines))], ['overflow', 'TextOverflow.ellipsis']);
      const text = call('Text', args);
      return node.header ? call('Semantics', [['header', 'true'], ['child', text]]) : text;
    }
    case 'icon': {
      const args = [[null, value(ctx, 'icon', node.icon, 'icon')]];
      if (node.color) { ctx.palette = true; args.push(['color', `p.${node.color}`]); }
      return call('Icon', args);
    }
    default: return fail(`a "${node.t}" node cannot stand here`);
  }
}

/** A use of a named section; its class is built by buildSection and collected on the run. */
function section(ctx, node) {
  const built = ctx.run.section(node.name, ctx);
  ctx.imports.add(`section:${node.name}`);
  const args = built.params.map(([name, type]) => {
    const action = ctx.design.actions.find((a) => a.name === name);
    if (action) return [name, actionRef(ctx, `@${name}`, action.args ?? [])];
    if (ctx.design.handles.some((h) => h.name === name)) return [name, handle(ctx, name)];
    const [expr, found] = field(ctx, name);
    if (JSON.stringify(found) !== type) fail(`section "${node.name}": "${name}" has another type here`);
    return [name, expr];
  });
  return call(built.cls, args);
}

/** `return <expr>;` with the locals the expression reads. */
function body(ctx, expr) {
  if (ctx.palette) ctx.imports.add(`${PKG}/shared/theme/palette.dart`);
  if (ctx.style) ctx.imports.add(`${PKG}/shared/theme/style.dart`);
  return [
    ...(ctx.palette ? ['    final p = AppPalette.of(context);'] : []),
    ...(ctx.style ? ['    final style = AppStyle.of(context);'] : []),
    ...print(expr, 4, 'return ', ';'),
  ];
}

const importLines = (imports) => [...imports].sort((a, b) => (a.startsWith('package:') === b.startsWith('package:') ? a.localeCompare(b) : a.startsWith('package:') ? -1 : 1)).map((i) => `import '${i}';`);
const file = (head, imports, blocks) => `${[head.trimEnd(), ...(imports.size ? ['', ...importLines(imports)] : []), ...blocks.flatMap((b) => ['', ...b])].join('\n')}\n`;

/** `{ files, wiring }` for one design: repo path -> Dart, and the brief for the hand-written side. */
export function generateScreen(design, { tokens, components, format = true, source } = {}) {
  const { errors } = lintScreenDesign(design, { tokens, components });
  if (errors.length) fail(`${design?.screen}: ${errors.join('; ')}`);
  const base = design.screen.replace(/^[sm]_/, '');
  const prefix = pascal(base);
  const dir = design.feature === 'admin' ? 'lib/admin' : `lib/features/${design.feature}`;
  const head = header(source ?? `${SCREENS}/${design.screen}.json`, design);
  const files = {};
  const sections = new Map();
  let switches = 0;

  /** Emits `entry` (a node, or one per device) as builder methods named `name`. */
  function builders(name, params, args, entry, make) {
    const groups = new Map();
    if (perDevice(entry)) {
      for (const device of DEVICES) {
        const node = entry[device] ?? entry[design.devices[0]] ?? Object.values(entry)[0];
        const key = JSON.stringify(node);
        if (!groups.has(key)) groups.set(key, { node, devices: [] });
        groups.get(key).devices.push(device);
      }
    } else groups.set('', { node: entry, devices: DEVICES });
    const method = (methodName, node) => {
      const { ctx, lines } = make(node);
      return { ctx, lines: ['', ...print(call(`Widget ${methodName}`, params.map((p) => [null, p])), 2, '', ' {'), ...lines, '  }'] };
    };
    if (groups.size === 1) return [method(name, [...groups.values()][0].node)];
    switches += 1;
    const made = [...groups.values()].map((g) => ({ ...g, name: `${name}${g.devices[0]}` }));
    const arms = made.map((g) => [g.devices.map((d) => `WindowSize.${SIZE[d]}`).join(' || '), call(g.name, args.map((a) => [null, a]))]);
    const imports = new Set([`${PKG}/shared/layout/breakpoints.dart`]);
    const pick = {
      ctx: { imports, params: new Map() },
      lines: ['', ...print(call(`Widget ${name}`, params.map((p) => [null, p])), 2, '', ' {'),
        ...print({ k: 'switch', subject: 'Breakpoints.of(MediaQuery.sizeOf(context).width)', arms }, 4, 'return ', ';'), '  }'],
    };
    return [pick, ...made.map((g) => method(g.name, g.node))];
  }

  const building = new Set();
  const run = {
    tokens,
    section(name, from) {
      const entry = design.sections[name] ?? fail(`unknown section "${name}"`);
      if (building.has(name)) fail(`section "${name}" contains itself`);
      const scoped = { ...from.fields, ...(from.item ?? {}) };
      const key = `${name}:${JSON.stringify(scoped)}`;
      if (sections.has(key)) return sections.get(key);
      building.add(name);
      const cls = `${pascal(design.feature)}${pascal(name)}Section`;
      const params = new Map();
      const imports = new Set(['package:flutter/material.dart']);
      const nodes = perDevice(entry) ? Object.values(entry) : [entry];
      if (nodes.some((n) => [...walk(n)].some((w) => w.node.t === 'sliver'))) fail(`section "${name}" holds a sliver: place it in the layout, not in a section`);
      const make = (node) => {
        const ctx = scope(design, scoped, 'section', run);
        const expr = widget(ctx, node, { scrolls: true });
        for (const [k, v] of ctx.params) {
          const had = params.get(k);
          if (had && JSON.stringify(had.type) !== JSON.stringify(v.type)) fail(`section "${name}": "${k}" has two types`);
          params.set(k, v);
        }
        return { ctx, lines: body(ctx, expr) };
      };
      // The device switch of a section lives inside it, so its methods only need the context.
      const methods = builders('_build', ['BuildContext context'], ['context'], entry, make);
      for (const m of methods) for (const i of m.ctx.imports) imports.add(i.startsWith('section:') ? `${i.slice(8)}.g.dart` : i);
      const typedefs = [];
      const fields = [...params].map(([k, v]) => {
        if (!v.type.list) return [k, v.type];
        const item = `${cls}${upper(k)}Item`;
        typedefs.push(record(item, v.type.list));
        return [k, `List<${item}>`];
      });
      const lines = dataClass(`class ${cls} extends StatelessWidget`, cls, fields, { key: true });
      lines.pop();
      // `_build` becomes `build` when the section has no switch.
      const out = methods.flatMap((m) => m.lines);
      if (methods.length === 1) lines.push('', '  @override', ...out.slice(1).map((l) => l.replace('Widget _build(', 'Widget build(')));
      else lines.push('', '  @override', '  Widget build(BuildContext context) => _build(context);', ...out);
      lines.push('}');
      const path = `${dir}/sections/${name}.g.dart`;
      const text = file(head, imports, [...typedefs, lines]);
      if (files[path] && files[path] !== text) fail(`section "${name}" is used with two different shapes`);
      files[path] = text;
      building.delete(name);
      const result = { cls, params: [...params].map(([k, v]) => [k, JSON.stringify(v.type)]) };
      sections.set(key, result);
      return result;
    },
  };

  const viewImports = new Set(['package:flutter/material.dart', `${base}_view_model.g.dart`]);
  const methods = [];
  const arms = [];
  for (const [state, { fields }] of Object.entries(design.states)) {
    const cls = `${prefix}${upper(state)}`;
    const make = (node) => {
      const ctx = scope(design, fields, 'view', run);
      return { ctx, lines: body(ctx, widget(ctx, node, {})) };
    };
    const made = builders(`_${state}`, ['BuildContext context', `${cls} v`], ['context', 'v'], design.layouts[state], make);
    for (const m of made) {
      for (const i of m.ctx.imports) viewImports.add(i.startsWith('section:') ? `../sections/${i.slice(8)}.g.dart` : i);
      methods.push(...m.lines);
    }
    arms.push([`final ${cls} v`, call(`_${state}`, [[null, 'context'], [null, 'v']])]);
  }

  const view = `${prefix}View`;
  const viewFields = [['state', `${prefix}State`], ['actions', `${prefix}Actions`], ...(design.handles.length ? [['handles', `${prefix}Handles`]] : [])];
  const lines = dataClass(`class ${view} extends StatelessWidget`, view, viewFields, { key: true });
  lines.pop();
  lines.push('', '  @override', '  Widget build(BuildContext context) {', ...print({ k: 'switch', subject: 'state', arms }, 4, 'return ', ';'), '  }', ...methods, '}');
  files[`${dir}/views/${base}_view.g.dart`] = file(head, viewImports, [lines]);

  const modelImports = new Set();
  const widgets = Object.values(design.states).some((s) => Object.values(s.fields).includes('Widget'));
  const types = [...design.actions.filter((a) => !a.args?.length).map(() => 'VoidCallback'), ...design.handles.map((h) => h.type), ...(widgets ? ['Widget'] : [])];
  if (types.some((t) => t === 'TabController' || t === 'AnimationController')) modelImports.add('package:flutter/material.dart');
  else if (types.length) modelImports.add('package:flutter/widgets.dart');
  const typedefs = new Map();
  const blocks = [[`sealed class ${prefix}State {`, `  const ${prefix}State();`, '}']];
  for (const [state, { fields, doc }] of Object.entries(design.states)) {
    for (const [name, type] of Object.entries(fields)) {
      if (!type.list) continue;
      const item = `${prefix}${upper(name)}Item`;
      const had = typedefs.get(item);
      if (had && had.shape !== JSON.stringify(type.list)) fail(`list "${name}" has two item shapes`);
      typedefs.set(item, { shape: JSON.stringify(type.list), lines: record(item, type.list) });
    }
    const cls = `${prefix}${upper(state)}`;
    blocks.push(dataClass(`final class ${cls} extends ${prefix}State`, cls, Object.entries(fields).map(([n, t]) => [n, dartType(t, `${prefix}${upper(n)}Item`)]), { doc }));
  }
  blocks.push(dataClass(`class ${prefix}Actions`, `${prefix}Actions`, design.actions.map((a) => [a.name, signature(a.args)])));
  if (design.handles.length) blocks.push(dataClass(`class ${prefix}Handles`, `${prefix}Handles`, design.handles.map((h) => [h.name, h.type])));
  files[`${dir}/views/${base}_view_model.g.dart`] = file(head, modelImports, [...[...typedefs.values()].map((t) => t.lines), ...blocks]);

  if (format) for (const [f, s] of Object.entries(files)) files[f] = dartFormat(s);
  return { files, wiring: brief(design, prefix, Object.keys(files), switches), switches };
}

function brief(design, prefix, paths, switches) {
  const show = (t) => (t.list ? `list of {${Object.entries(t.list).map(([k, v]) => `${k}: ${v}`).join(', ')}}` : t);
  const row = (items, none) => (items.length ? items : [none]);
  return [
    `# Wiring brief: ${design.screen}`,
    '',
    `Figma ${design.fileKey} node ${design.nodeId}, ${design.owner}-owned. Devices: ${design.devices.join(', ')}. Breakpoint switches: ${switches}.`,
    '',
    '## Generated (do not edit)',
    ...paths.map((p) => `- \`${p}\``),
    '',
    `## ${prefix}State`,
    ...Object.entries(design.states).flatMap(([state, { fields }]) => row(Object.entries(fields).map(([n, t]) => `- ${prefix}${upper(state)}.${n}: ${show(t)}`), `- ${prefix}${upper(state)}: no fields`)),
    '',
    `## ${prefix}Actions`,
    ...row(design.actions.map((a) => `- ${a.name}(${(a.args ?? []).join(', ')})${a.target ? ` -> ${a.target}` : ''}`), '- none'),
    '',
    `## ${prefix}Handles (the page creates and disposes them)`,
    ...row(design.handles.map((h) => `- ${h.name}: ${h.type}`), '- none'),
    '',
    '## Backend checklist',
    '- [ ] Every new Firestore read states its reads per user per day',
    '- [ ] Every shared write bumps its heads marker by exactly +1 in the same batch',
    '- [ ] A new Hive box is opened at startup, synced if personal, cleared on sign-out',
    '',
  ].join('\n');
}

/** Every design in `dir` generated: `{ files, wiring: { screen: brief }, screens }`. */
export function generateAll(dir, options) {
  const names = fs.existsSync(dir) ? fs.readdirSync(dir).filter((f) => f.endsWith('.json')).sort() : [];
  const files = {};
  const wiring = {};
  for (const name of names) {
    const design = JSON.parse(fs.readFileSync(path.join(dir, name), 'utf8'));
    const out = generateScreen(design, { ...options, source: `${SCREENS}/${name}` });
    for (const [f, s] of Object.entries(out.files)) {
      // A shared section keeps the header of the first screen that writes it.
      const bare = (t) => t.split('\n').slice(2).join('\n');
      if (files[f] && bare(files[f]) !== bare(s)) fail(`${f}: two screens give it different content`);
      files[f] ??= s;
    }
    wiring[design.screen] = out.wiring;
  }
  return { files, wiring, screens: names.length };
}

/** One line per file under `root` that is missing, stale or no longer generated. */
export function stale(root, files) {
  const read = (f) => (fs.existsSync(path.join(root, f)) ? fs.readFileSync(path.join(root, f), 'utf8') : null);
  const ours = ['lib/features', 'lib/admin'].flatMap((d) => (fs.existsSync(path.join(root, d))
    ? fs.readdirSync(path.join(root, d), { recursive: true }).map((f) => `${d}/${f.split(path.sep).join('/')}`) : []))
    .filter((f) => f.endsWith('.g.dart') && !(f in files) && read(f).split('\n', 1)[0].includes(`by ${TOOL} `));
  return [
    ...Object.keys(files).filter((f) => read(f) !== files[f]).map((f) => `${f} is ${read(f) === null ? 'missing' : 'stale'}: run node ${TOOL}`),
    ...ours.map((f) => `${f} has no design any more: delete it`),
  ];
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const arg = (name, fallback) => { const i = process.argv.indexOf(name); return i < 0 ? fallback : path.resolve(process.argv[i + 1]); };
  const json = (f) => JSON.parse(fs.readFileSync(path.join(repo, f), 'utf8'));
  const outRoot = arg('--out-root', repo);
  try {
    const out = generateAll(arg('--screens-dir', path.join(repo, SCREENS)), {
      tokens: json('tools/figma/design/tokens.json'), components: json('tools/figma/design/components.json'),
    });
    if (!process.argv.includes('--check')) {
      for (const [f, s] of Object.entries(out.files)) {
        fs.mkdirSync(path.dirname(path.join(outRoot, f)), { recursive: true });
        fs.writeFileSync(path.join(outRoot, f), s);
      }
      const wiringDir = arg('--wiring-dir', path.join(repo, 'build/figma_out/wiring'));
      for (const [screen, text] of Object.entries(out.wiring)) {
        fs.mkdirSync(wiringDir, { recursive: true });
        fs.writeFileSync(path.join(wiringDir, `${screen}.md`), text);
      }
    }
    const problems = stale(outRoot, out.files);
    if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
    console.log(`${out.screens} screens, ${Object.keys(out.files).length} generated files are current`);
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
}

#!/usr/bin/env node
// The screen design JSON (pointer-design-screen/v1): its shape, its lint, and the Figma script
// that reads it from the canonical `Screen / *` sets (run the string through use_figma).
// CLI: pull.mjs --from <raw.json> [--out <file>] [--check-lint]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const SCHEMA = 'pointer-design-screen/v1';
export const DEVICES = ['Phone', 'Tablet', 'Desktop'];
export const HANDLE_TYPES = ['TextEditingController', 'FocusNode', 'ScrollController', 'TabController', 'AnimationController'];
const SCALARS = ['String', 'int', 'double', 'bool'];
const NODE_TYPES = ['frame', 'comp', 'text', 'icon', 'slot', 'repeat', 'code_owned', 'sliver', 'section'];
const DART_WORDS = new Set(('abstract as assert async await base break case catch class const continue default deferred do dynamic else enum export extends extension external factory false final finally for get hide if implements import in interface is late library mixin new null of on operator part required rethrow return sealed set show static super switch sync this throw true try type typedef var void when while with yield').split(' '));
const DEFAULT_NAME = /^(Frame|Group|Rectangle|Vector|Ellipse|Line|Polygon|Star|Slice|Section|Component|Instance|Union|Subtract)( \d+)?$/;

const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
// Names end up in Dart source, so only plain identifiers get through.
export const isIdent = (v) => typeof v === 'string' && /^[a-z][A-Za-z0-9]*$/.test(v) && !DART_WORDS.has(v);
const isSnake = (v) => typeof v === 'string' && /^[a-z][a-z0-9]*(_[a-z0-9]+)*$/.test(v);

/** A layout entry is a node, or one node per device. */
export const perDevice = (entry) => isObj(entry) && !('t' in entry);

/** Every node under `node` (itself included), with its direct parent. */
export function* walk(node, parent = null, at = 'root') {
  if (!isObj(node)) return;
  yield { node, parent, at };
  for (const [i, c] of (node.c ?? []).entries()) yield* walk(c, node, `${at}.c[${i}]`);
  if (node.of) yield* walk(node.of, node, `${at}.of`);
  if (node.row) yield* walk(node.row, node, `${at}.row`);
}

/** Every tree of a design: [label, node]. */
export function trees(design) {
  const out = [];
  for (const [group, entries] of [['layouts', design.layouts], ['sections', design.sections]]) {
    for (const [key, entry] of Object.entries(entries ?? {})) {
      if (perDevice(entry)) for (const [dev, node] of Object.entries(entry)) out.push([`${group}.${key}.${dev}`, node]);
      else out.push([`${group}.${key}`, entry]);
    }
  }
  return out;
}

/** Shape errors, as strings; empty when the design is well formed. */
export function validateScreenDesign(design) {
  if (!isObj(design)) return ['design is not an object'];
  const errors = [];
  const bad = (msg) => errors.push(msg);
  if (design.$schema !== SCHEMA) bad(`$schema must be "${SCHEMA}"`);
  if (!isSnake(design.screen)) bad('screen must be snake_case');
  if (!isSnake(design.feature)) bad('feature must be snake_case');
  for (const k of ['fileKey', 'nodeId']) if (typeof design[k] !== 'string' || /[\r\n]/.test(design[k])) bad(`${k} must be a one-line string`);
  if (!['code', 'figma'].includes(design.owner)) bad('owner must be "code" or "figma"');
  if (!Array.isArray(design.devices) || !design.devices.length || design.devices.some((d) => !DEVICES.includes(d))) bad(`devices must list some of ${DEVICES.join(', ')}`);

  const fields = (where, map) => {
    if (!isObj(map)) return bad(`${where} must be an object`);
    for (const [name, type] of Object.entries(map)) {
      if (!isIdent(name)) bad(`${where}.${name}: not a Dart identifier`);
      if (SCALARS.includes(type)) continue;
      // A part the page builds (a chart, a stateful body), placed by a code_owned node with `field`.
      if (type === 'Widget' && where.startsWith('states.')) continue;
      const item = type?.list;
      if (!isObj(item) || !Object.keys(item).length || Object.entries(item).some(([k, v]) => !isIdent(k) || !SCALARS.includes(v))) bad(`${where}.${name}: type must be ${SCALARS.join(', ')} or {"list": {field: type}}`);
    }
  };
  if (!isObj(design.states) || !Object.keys(design.states).length) bad('states must name at least one state');
  else for (const [name, state] of Object.entries(design.states)) {
    if (!isIdent(name) || ['view', 'state', 'actions', 'handles'].includes(name)) bad(`state "${name}": not a usable name`);
    fields(`states.${name}.fields`, state?.fields);
  }
  const named = (list, where, check) => {
    if (!Array.isArray(list)) return bad(`${where} must be a list`);
    const seen = new Set();
    for (const e of list) {
      if (!isIdent(e?.name)) bad(`${where}: "${e?.name}" is not a Dart identifier`);
      else if (seen.has(e.name)) bad(`${where}: "${e.name}" twice`);
      else { seen.add(e.name); check(e); }
    }
  };
  named(design.actions, 'actions', (a) => {
    if (a.args !== undefined && (!Array.isArray(a.args) || a.args.some((t) => !SCALARS.includes(t)))) bad(`actions.${a.name}.args must be types among ${SCALARS.join(', ')}`);
  });
  named(design.handles, 'handles', (h) => { if (!HANDLE_TYPES.includes(h.type)) bad(`handles.${h.name}.type must be one of ${HANDLE_TYPES.join(', ')}`); });
  if (!isObj(design.sections)) bad('sections must be an object');
  else for (const name of Object.keys(design.sections)) if (!isSnake(name)) bad(`section "${name}" must be snake_case`);
  if (!isObj(design.layouts)) bad('layouts must be an object');
  if (errors.length) return errors;
  for (const [label, tree] of trees(design)) {
    if (!isObj(tree)) { bad(`${label} is not a node`); continue; }
    for (const { node, at } of walk(tree, null, label)) if (!NODE_TYPES.includes(node.t)) bad(`${at}: unknown node type "${node.t}"`);
  }
  return errors;
}

/** `{ errors, warnings }` for a well formed design against the design tokens and the component index. */
export function lintScreenDesign(design, { tokens, components }) {
  const errors = validateScreenDesign(design);
  const warnings = [];
  if (design?.owner === 'code') warnings.push(`${design.screen} is code-owned: Figma is regenerated from code, so these edits will be overwritten`);
  if (errors.length) return { errors, warnings };
  const sets = { color: tokens.palette.light, radius: tokens.radii, space: tokens.space, style: tokens.typeScale.styles };
  for (const state of Object.keys(design.states)) {
    const entry = design.layouts[state];
    if (!entry) errors.push(`layouts: state "${state}" has no layout`);
    else if (perDevice(entry)) for (const d of design.devices) if (!entry[d]) errors.push(`layouts.${state}: device "${d}" has no layout`);
  }
  for (const state of Object.keys(design.layouts)) if (!design.states[state]) errors.push(`layouts: "${state}" is not a declared state`);
  for (const [label, tree] of trees(design)) {
    for (const { node, at } of walk(tree, null, label)) {
      const token = (value, set, key) => {
        if (value !== undefined && value !== 0 && !Object.hasOwn(sets[set], value)) errors.push(`${at}: ${key} ${JSON.stringify(value)} is a raw value, not a ${set} token`);
      };
      token(node.fill, 'color', 'fill');
      token(node.color, 'color', 'color');
      token(node.radius, 'radius', 'radius');
      token(node.gap, 'space', 'gap');
      token(node.rowGap, 'space', 'rowGap');
      for (const [side, v] of Object.entries(node.pad ?? {})) token(v, 'space', `pad.${side}`);
      // These two are written into the Dart code as they are.
      if (node.main !== undefined && !['start', 'center', 'end', 'spaceBetween', 'spaceAround', 'spaceEvenly'].includes(node.main)) errors.push(`${at}: unknown main "${node.main}"`);
      if (node.cross !== undefined && !['start', 'center', 'end', 'stretch'].includes(node.cross)) errors.push(`${at}: unknown cross "${node.cross}"`);
      if (node.t === 'text') token(node.style ?? '(none)', 'style', 'text style');
      for (const k of ['stroke', 'font', 'family', 'size', 'weight', 'fontFamily', 'fontSize', 'fontWeight']) {
        if (node[k] !== undefined) errors.push(`${at}: raw "${k}": use a token or a kit widget`);
      }
      if (node.name !== undefined && DEFAULT_NAME.test(node.name)) errors.push(`${at}: default Figma layer name "${node.name}"`);
      if (node.t === 'text' && !node.field && !node.src && !node.lit) errors.push(`${at}: unnamed data text "${node.text}": name the layer {field}`);
      if (node.t === 'comp' && !components[node.comp]) errors.push(`${at}: "${node.comp}" is not a component; mark it code_owned`);
      if (node.t === 'frame' && !node.dir && (node.c?.length ?? 0) > 1) errors.push(`${at}: frame without auto layout`);
    }
  }
  return { errors, warnings };
}

// Runs inside Figma (use_figma), so it uses nothing from this module; `opts` is inlined.
async function pullInFigma(figma, opts) {
  const pages = figma.root.children;
  const page = async (name) => {
    const p = pages.find((x) => x.name === name);
    if (p) await p.loadAsync();
    return p;
  };
  const source = await page(opts.page03bName);
  if (!source) throw new Error('missing page ' + opts.page03bName);
  const drafts = await page(opts.page05Name);
  const vars = new Map((await figma.variables.getLocalVariablesAsync()).map((v) => [v.id, v.name]));
  const styles = new Map((await figma.getLocalTextStylesAsync()).map((s) => [s.id, s.name]));
  const tail = (name) => name.slice(name.indexOf('/') + 1);
  const bound = (n, field) => (n.boundVariables?.[field] ? tail(vars.get(n.boundVariables[field].id) ?? '') : undefined);
  const hex = (c) => '#' + [c.r, c.g, c.b].map((x) => Math.round(x * 255).toString(16).padStart(2, '0')).join('').toUpperCase();
  const paint = (p) => {
    if (!p || p.visible === false) return undefined;
    const id = p.boundVariables?.color?.id;
    return id ? tail(vars.get(id) ?? id) : p.color ? hex(p.color) : p.type;
  };
  const camel = (s) => s.replace(/[^A-Za-z0-9]+(.)?/g, (_, c) => (c ? c.toUpperCase() : '')).replace(/^./, (c) => c.toLowerCase());
  const space = (n, field) => (n[field] ? bound(n, field) ?? n[field] : undefined);
  const tidy = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));
  const PRESS = ['PillButton', 'CircleIconButton'];
  const INPUT = ['SearchBox', 'AppTextField'];

  async function convert(n, ctx) {
    if (n.visible === false) return null;
    const kids = async (list) => (await Promise.all(list.map((c) => convert(c, ctx)))).filter(Boolean);
    const size = tidy({ w: n.layoutSizingHorizontal === 'FILL' ? 'fill' : undefined, h: n.layoutSizingVertical === 'FILL' ? 'fill' : undefined });
    const common = tidy({ sizing: Object.keys(size).length ? size : undefined, w_: n.width, h: n.height });
    const src = n.getSharedPluginData('pointer', 'src') || undefined;
    if (n.type === 'TEXT') {
      const field = /^\{(\w+)\}$/.exec(n.name)?.[1];
      // A layer still named after its own words, with no digits in them, is a fixed label.
      const lit = !field && n.name === n.characters.slice(0, n.name.length) && !/\d/.test(n.characters) ? true : undefined;
      if (field) ctx.fields[field] ??= 'String';
      const style = styles.get(n.textStyleId);
      return tidy({ t: 'text', name: n.name, text: n.characters, field, lit, src, style: style ? tail(style) : undefined, color: paint(n.fills?.[0]), maxLines: n.maxLines || undefined, ...common });
    }
    if (n.name.startsWith('icon ') || n.name.startsWith('icon-')) {
      const vector = n.findOne((v) => v.fills?.length);
      return tidy({ t: 'icon', name: n.name, icon: n.name.slice(5), color: paint(vector?.fills?.[0]), ...common });
    }
    if (n.type === 'INSTANCE') {
      const main = await n.getMainComponentAsync();
      const owner = main.parent?.type === 'COMPONENT_SET' ? main.parent : main;
      const comp = owner.name;
      const props = {};
      for (const [key, p] of Object.entries(n.componentProperties)) {
        if (p.type === 'SLOT' || p.type === 'INSTANCE_SWAP') continue;
        const name = camel(key.split('#')[0]);
        const value = p.value === 'True' ? true : p.value === 'False' ? false : p.value;
        const field = typeof value === 'string' && /^\{(\w+)\}$/.exec(value)?.[1];
        if (field) ctx.fields[field] ??= 'String';
        props[name] = value;
      }
      for (const r of n.reactions ?? []) {
        if (r.trigger?.type !== 'ON_CLICK') continue;
        const to = (r.actions ?? [r.action]).find((a) => a?.destinationId)?.destinationId;
        const target = to && (await figma.getNodeByIdAsync(to));
        if (!target) continue;
        const title = (target.parent?.type === 'COMPONENT_SET' ? target.parent : target).name.replace(/^Screen \/ /, '');
        const name = camel('on open ' + title);
        ctx.actions[name] = { name, target: title };
        props[PRESS.includes(comp) ? 'onPressed' : 'onTap'] = '@' + name;
      }
      if (INPUT.includes(comp)) {
        const name = camel(n.name) + 'Controller';
        ctx.handles[name] = { name, type: 'TextEditingController' };
        props.controller = '$' + name;
      }
      const slots = [];
      for (const s of n.findAll((x) => x.type === 'SLOT')) slots.push({ t: 'slot', slot: camel(s.name), c: await kids(s.children) });
      const rest = tidy({ props: Object.keys(props).length ? props : undefined, c: slots.length ? slots : undefined, src, ...common });
      if (/code-owned/i.test(owner.description ?? '')) return { t: 'code_owned', widget: comp, args: rest.props ?? {}, ...common };
      return { t: 'comp', name: n.name, comp, ...rest };
    }
    const list = /^(repeat|sliver):\{(\w+)\}$/.exec(n.name);
    if (list) {
      const item = { fields: {}, actions: ctx.actions, handles: ctx.handles, sections: ctx.sections };
      const first = n.children.length ? await convert(n.children[0], item) : null;
      ctx.fields[list[2]] ??= { list: item.fields };
      return list[1] === 'repeat' ? { t: 'repeat', field: list[2], of: first } : { t: 'sliver', field: list[2], row: first };
    }
    const section = /^section:(\w+)$/.exec(n.name)?.[1];
    const pad = tidy({ left: space(n, 'paddingLeft'), right: space(n, 'paddingRight'), top: space(n, 'paddingTop'), bottom: space(n, 'paddingBottom') });
    const auto = n.layoutMode && n.layoutMode !== 'NONE';
    const align = { CENTER: 'center', MAX: 'end', SPACE_BETWEEN: 'spaceBetween' };
    const node = tidy({
      t: 'frame', name: section ?? n.name,
      dir: auto ? (n.layoutMode === 'HORIZONTAL' ? 'row' : 'col') : undefined,
      wrap: n.layoutWrap === 'WRAP' || undefined,
      gap: space(n, 'itemSpacing'), rowGap: space(n, 'counterAxisSpacing'),
      pad: Object.keys(pad).length ? pad : undefined,
      main: align[n.primaryAxisAlignItems], cross: align[n.counterAxisAlignItems],
      fill: paint(n.fills?.[0]), stroke: paint(n.strokes?.[0]),
      radius: n.topLeftRadius ? bound(n, 'topLeftRadius') ?? n.topLeftRadius : undefined,
      c: await kids(n.children ?? []), ...common,
    });
    if (!section) return node;
    ctx.sections[section] = node;
    return { t: 'section', name: section };
  }

  const out = [];
  for (const meta of opts.screens) {
    const wanted = 'Screen / ' + meta.title;
    const find = (p) => p?.findAll((n) => n.name === wanted && (n.type === 'COMPONENT_SET' || n.type === 'COMPONENT'))[0];
    const set = find(source) ?? find(drafts);
    if (!set) throw new Error('no ' + wanted);
    const variants = set.type === 'COMPONENT_SET' ? set.children.filter((c) => c.type === 'COMPONENT') : [set];
    const states = {};
    const byState = {};
    const actions = {};
    const handles = {};
    const sections = {};
    const devices = new Set();
    for (const v of variants) {
      const props = v.variantProperties ?? Object.fromEntries(v.name.split(',').map((kv) => kv.split('=').map((s) => s.trim())));
      const device = props.Device ?? 'Phone';
      const state = /state: (\w+)/.exec(v.getSharedPluginData('pointer', 'id'))?.[1] ?? props.State ?? 'data';
      const id = camel(state.replace(/_/g, ' '));
      devices.add(device);
      states[id] ??= { fields: {} };
      const root = await convert(v, { fields: states[id].fields, actions, handles, sections });
      root.name = 'root';
      delete root.w_;
      delete root.h;
      (byState[id] ??= {})[device] = root;
    }
    const layouts = {};
    for (const [state, per] of Object.entries(byState)) {
      const list = Object.values(per);
      const same = list.every((t) => JSON.stringify(t) === JSON.stringify(list[0]));
      layouts[state] = same && list.length === devices.size ? list[0] : per;
    }
    out.push({
      $schema: opts.schema, screen: meta.screen, feature: meta.feature, fileKey: figma.fileKey ?? opts.fileKey ?? '', nodeId: set.id, owner: meta.owner ?? 'code',
      devices: opts.devices.filter((d) => devices.has(d)), states, actions: Object.values(actions), handles: Object.values(handles), sections, layouts,
    });
  }
  return { screens: out };
}

/** The use_figma script for `screens`: [{ title, screen, feature, owner }]. */
export function buildPullScript({ page03bName = '03b - Screen Sources (Generated)', page05Name = '05 - Feature Development', screens, fileKey }) {
  const opts = { page03bName, page05Name, screens, fileKey, schema: SCHEMA, devices: DEVICES };
  return `return await (${pullInFigma.toString()})(figma, ${JSON.stringify(opts)});`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const json = (f) => JSON.parse(fs.readFileSync(f, 'utf8'));
  const arg = (name) => { const i = process.argv.indexOf(name); return i < 0 ? undefined : process.argv[i + 1]; };
  const from = arg('--from');
  if (!from) { console.error('usage: pull.mjs --from <raw.json> [--out <file>] [--check-lint]'); process.exit(2); }
  const raw = json(from);
  const screens = raw.screens ?? [raw];
  if (arg('--out') && screens.length !== 1) { console.error('--out takes one screen'); process.exit(2); }
  const tokens = json(path.join(root, 'tools/figma/design/tokens.json'));
  const components = json(path.join(root, 'tools/figma/design/components.json'));
  const checking = process.argv.includes('--check-lint');
  let failed = false;
  for (const design of screens) {
    const shape = validateScreenDesign(design);
    const { errors, warnings } = shape.length ? { errors: shape, warnings: [] } : lintScreenDesign(design, { tokens, components });
    for (const w of warnings) console.warn(`warning: ${w}`);
    for (const e of errors) console.error(`${checking || shape.length ? 'error' : 'lint'}: ${e}`);
    if (shape.length || (checking && errors.length)) { failed = true; continue; }
    const out = arg('--out') ?? path.join(root, 'tools/figma/design/screens', `${design.screen}.json`);
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out, JSON.stringify(design, null, 2) + '\n');
    console.log(`wrote ${path.relative(root, path.resolve(out))}`);
  }
  process.exit(failed ? 1 : 0);
}

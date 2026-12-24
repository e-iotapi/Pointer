#!/usr/bin/env node
// Writes the look of the kit widgets, lib/shared/widgets/<widget>.style.g.dart, from
// tools/figma/design/kit_styles.json. `--check` fails when a file is stale, missing or orphaned.
// See docs/topics/05_ui_and_routing.md "Widget kit".
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SPEC = 'tools/figma/design/kit_styles.json';
const TOKENS = 'tools/figma/design/tokens.json';
const OUT = 'lib/shared/widgets';
const TOOL = 'tools/figma/codegen_kit_styles.mjs';
const HEADER = `// GENERATED from ${SPEC} by ${TOOL} — do not edit.\n// Run \`node ${TOOL}\` to regenerate.\n`;

const bad = (at, v) => { throw new Error(`${SPEC}: ${at}: cannot use ${JSON.stringify(v)}`); };
const ident = (at, v) => (/^[a-zA-Z]\w*$/.test(v) ? v : bad(at, v));

function number(v, at, tokens) {
  if (Number.isFinite(v)) return String(v);
  const [, set, name] = /^(Space|Sizes)\.(\w+)$/.exec(v) ?? bad(at, v);
  return name in tokens[set.toLowerCase()] ? v : bad(at, v);
}

function color(v, at, tokens) {
  if (v?.mix) return `Color.lerp(${color(v.mix[0], at, tokens)}, ${color(v.mix[1], at, tokens)}, ${number(v.mix[2], at, tokens)})!`;
  if (v?.light) return `p.isDark ? ${color(v.dark, at, tokens)} : ${color(v.light, at, tokens)}`;
  if (v === 'transparent') return 'Colors.transparent';
  if (/^#[0-9A-F]{8}$/.test(v)) return `const Color(0x${v.slice(1)})`;
  return /^[a-z]\w*(\.\w+)?$/.test(v) ? `p.${v}` : bad(at, v);
}

// Each type: its Dart type, what it reads (palette, style or nothing) and its expression,
// `{ head, args }` for a call whose arguments may be split over lines.
const TYPES = {
  number: { dart: 'double', expr: (v, at, t) => ({ head: number(v, at, t) }) },
  radius: { dart: 'double', reads: (v) => typeof v === 'string' && 'AppStyle s',
    expr: (v, at, t) => ({ head: typeof v === 'string' ? `s.shape.${ident(at, v)}` : number(v, at, t) }) },
  insets: { dart: 'EdgeInsets', expr: (v, at, t) => {
    const ctor = Object.keys(v).every((k) => k === 'horizontal' || k === 'vertical') ? 'symmetric' : 'only';
    return { head: `EdgeInsets.${ctor}`, args: Object.entries(v).map(([k, n]) => `${ident(at, k)}: ${number(n, at, t)}`), isConst: true };
  } },
  color: { dart: 'Color', reads: () => 'AppPalette p', expr: (v, at, t) => ({ head: color(v, at, t) }) },
  text: { dart: 'TextStyle', reads: () => 'AppStyle s', expr: ({ style, ...over }, at, t) => {
    const args = Object.entries(over).map(([k, n]) =>
      k === 'fontWeight' ? `${k}: FontWeight.w${number(n, at, t)}`
        : k === 'fontSize' || k === 'letterSpacing' ? `${k}: ${number(n, at, t)}` : bad(at, k));
    const head = `s.text.${ident(at, style)}`;
    return args.length ? { head: `${head}.copyWith`, args } : { head };
  } },
};

// `<lead> <expr><end>` laid out as dart format (tall style, 80 columns) does, so that
// CI needs no Dart to compare.
function lay(indent, lead, { head, args, isConst }, end) {
  const pad = ' '.repeat(indent);
  const flat = args ? `${head}(${args.join(', ')})` : head;
  const one = `${pad}${lead} ${flat}${end}`;
  if (one.length <= 80) return one;
  // A method call after a member's `=>` moves down whole if it fits there; every other call splits.
  const arm = end === ',';
  const below = `${pad}${arm ? '  ' : '    '}${flat}${end}`;
  if ((!args || (!arm && !isConst)) && below.length <= 80) return `${pad}${lead}\n${below}`;
  if (!args) throw new Error(`too long for one line: ${flat}`);
  return `${pad}${lead} ${head}(\n${args.map((a) => `${pad}  ${a},\n`).join('')}${pad})${end}`;
}

function member(widget, name, token, variants, tokens) {
  const at = `${widget}.${ident(widget, name)}`;
  const type = TYPES[token.type] ?? bad(at, token.type);
  if (!token.by) {
    const e = type.expr(token.value, at, tokens);
    const reads = type.reads?.(token.value);
    return reads ? lay(2, `static ${type.dart} ${name}(${reads}) =>`, e, ';')
      : lay(2, `static const ${type.dart} ${name} =`, e, ';');
  }
  const axis = variants[token.by] ?? bad(at, token.by);
  const keys = Object.keys(token.values);
  if (axis === 'bool' && [...keys].sort().join() !== 'false,true') bad(at, keys);
  const reads = Object.values(token.values).map((v) => type.reads?.(v)).find(Boolean);
  const params = [reads, `${ident(at, axis)} ${ident(at, token.by)}`].filter(Boolean).join(', ');
  const arms = keys.map((k) => {
    const e = type.expr(token.values[k], at, tokens);
    if (e.isConst) e.head = `const ${e.head}`;
    return lay(4, `${axis === 'bool' ? k : `${axis}.${ident(at, k)}`} =>`, e, ',');
  });
  const open = `  static ${type.dart} ${name}(${params}) => switch (${token.by}) {`;
  if (open.length > 80) throw new Error(`too long for one line: ${open.trim()}`);
  return `${open}\n${arms.join('\n')}\n  };`;
}

/// Repo path -> text of every generated file.
export function generate(spec, tokens) {
  const files = {};
  for (const [widget, { variants = {}, tokens: look }] of Object.entries(spec.widgets)) {
    if (!/^[a-z]+(_[a-z]+)*$/.test(widget)) bad('widgets', widget);
    const cls = widget.replace(/(?:^|_)([a-z])/g, (_, c) => c.toUpperCase());
    const members = Object.entries(look).map(([n, t]) => member(widget, n, t, variants, tokens));
    files[`${OUT}/${widget}.style.g.dart`] =
      `${HEADER}part of '${widget}.dart';\n\nabstract final class ${cls}Style {\n${members.join('\n')}\n}\n`;
  }
  return files;
}

/// One line per generated file under root that differs from files.
export function stale(root, files) {
  const read = (f) => (fs.existsSync(path.join(root, f)) ? fs.readFileSync(path.join(root, f), 'utf8') : null);
  const orphans = fs.readdirSync(path.join(root, OUT)).map((f) => `${OUT}/${f}`)
    .filter((f) => f.endsWith('.style.g.dart') && !(f in files));
  return [
    ...Object.keys(files).filter((f) => read(f) !== files[f]).map((f) => `${f} is stale: run node ${TOOL}`),
    ...orphans.map((f) => `${f} is not in ${SPEC}: delete it`),
  ];
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const json = (f) => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
  const files = generate(json(SPEC), json(TOKENS));
  if (!process.argv.includes('--check')) for (const [f, s] of Object.entries(files)) fs.writeFileSync(path.join(root, f), s);
  const problems = stale(root, files);
  if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
  console.log(`${Object.keys(files).length} kit style files are current`);
}

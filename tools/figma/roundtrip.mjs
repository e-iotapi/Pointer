#!/usr/bin/env node
// Compares a design tree (tools/figma/pull.mjs) with the tree_emitter.dart export of the
// generated view, node by node. CLI: roundtrip.mjs <design.json> <exported.json> [--tolerance 2]
// The design file is a node, or a screen design with [--state <name>] [--device <name>].
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { perDevice } from './pull.mjs';

const clean = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));
const box = (n) => clean({ x: n.x, y: n.y, w: n.w_, h: n.h });
// A frame that only wraps (no component, no paint, at most one child) is not part of the design.
const collapse = (node) => (node.kind === 'frame' && !node.fill && node.kids.length <= 1 ? node.kids : [node]);

function fromDesign(n, sections, device) {
  if (n.t === 'section') {
    const entry = sections[n.name];
    return fromDesign(perDevice(entry) ? entry[device] ?? Object.values(entry)[0] : entry, sections, device);
  }
  const kids = (list) => list.flatMap((c) => fromDesign(c, sections, device));
  if (n.t === 'slot') return kids(n.c ?? []);
  if (n.t === 'repeat' || n.t === 'sliver') {
    const item = { kind: 'repeat', kids: kids([n.of ?? n.row]) };
    return n.t === 'sliver' ? [{ kind: 'comp', comp: 'SliverRowGroup', box: box(n), kids: [item] }] : [item];
  }
  const kind = n.t === 'code_owned' ? 'comp' : n.t;
  return collapse(clean({
    kind, comp: n.comp ?? n.widget, dir: n.dir, fill: n.fill, radius: n.radius, gap: n.gap, style: n.style, color: n.color,
    text: n.t === 'text' && !n.field ? n.text : undefined, box: box(n), kids: kids(n.c ?? []),
  }));
}

// What the component was given (marked `slot` by the emitter); its own insides are the kit's business.
function passed(n, comp) {
  return (n.c ?? []).flatMap((c) => (c.slot?.some((s) => s.of === comp) ? [c] : passed(c, comp)));
}

function fromExport(n) {
  const common = { fill: n.fill, radius: n.radius, box: box(n) };
  if (n.comp) return [clean({ kind: 'comp', comp: n.comp, ...common, kids: passed(n, n.comp).flatMap(fromExport) })];
  if (n.t === 'text') return [clean({ kind: 'text', text: n.text.s, size: n.text.size, weight: n.text.weight, color: n.text.color, box: box(n), kids: [] })];
  if (n.t === 'icon') return [clean({ kind: 'icon', color: n.icon?.color, box: box(n), kids: [] })];
  return collapse(clean({ kind: n.t, dir: n.layout?.dir, gap: n.layout?.gap, ...common, kids: (n.c ?? []).flatMap(fromExport) }));
}

/** The differences, each `{ path, kind, expected, actual }`; empty when the export matches the design. */
export function diffRoundTrip(designTree, exportedTree, { tolerance = 2, tokens, mode = 'light', sections = {}, device = 'Phone' } = {}) {
  const diffs = [];
  const add = (at, kind, expected, actual) => diffs.push({ path: at, kind, expected, actual });
  const hex = (name) => {
    const e = tokens?.palette[mode][name];
    return e && `${e.hex}${Math.round((e.alpha ?? 1) * 255).toString(16).padStart(2, '0')}`.toUpperCase();
  };
  // Token bindings: the export holds values, so a design token is looked up first.
  const bound = (at, key, want, got) => {
    if (want !== undefined && got !== undefined && String(want).toUpperCase() !== String(got).toUpperCase()) add(at, 'token', `${key} ${want}`, `${key} ${got}`);
  };
  function compare(d, e, at) {
    if (d.kind !== e.kind) return add(at, 'structure', d.kind, e.kind);
    if (d.comp !== e.comp) add(at, 'component', d.comp, e.comp);
    if (d.dir && e.dir && d.dir !== e.dir) add(at, 'structure', `dir ${d.dir}`, `dir ${e.dir}`);
    if (d.text !== undefined && d.text !== e.text) add(at, 'text', d.text, e.text);
    if (tokens) {
      if (d.fill) bound(at, 'fill', hex(d.fill), e.fill);
      if (d.color) bound(at, 'color', hex(d.color), e.color);
      if (d.radius) bound(at, 'radius', tokens.radii[d.radius], e.radius);
      if (d.gap) bound(at, 'gap', tokens.space[d.gap], e.gap);
      const style = d.style && tokens.typeScale.styles[d.style];
      if (style) {
        bound(at, 'size', style.fontSize, e.size);
        bound(at, 'weight', style.fontWeight, e.weight);
      }
    }
    for (const k of ['x', 'y', 'w', 'h']) {
      const want = d.box?.[k];
      const got = e.box?.[k];
      if (want !== undefined && got !== undefined && Math.abs(want - got) > tolerance) add(at, 'box', `${k} ${want}`, `${k} ${got}`);
    }
    children(d.kids, e.kids, at);
  }
  function children(want, got, at) {
    let j = 0;
    want.forEach((d, i) => {
      const here = `${at}/${i}:${d.comp ?? d.kind}`;
      if (d.kind !== 'repeat') {
        if (j >= got.length) return add(here, 'structure', d.comp ?? d.kind, 'nothing');
        return compare(d, got[j++], here);
      }
      // A repeat stands for every following node of its template's kind.
      const [template] = d.kids;
      const next = want[i + 1];
      while (j < got.length && got[j].kind === template.kind && got[j].comp === template.comp
        && !(next && next.comp === template.comp && got.length - j <= want.length - i - 1)) compare(template, got[j++], `${here}[${j - 1}]`);
    });
    for (; j < got.length; j++) add(`${at}/${j}`, 'structure', 'nothing', got[j].comp ?? got[j].kind);
  }
  // Both roots are wrappers or both are not, after collapsing.
  children(fromDesign(designTree, sections, device), fromExport(exportedTree), 'root');
  return diffs;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const json = (f) => JSON.parse(fs.readFileSync(f, 'utf8'));
  const arg = (name) => { const i = process.argv.indexOf(name); return i < 0 ? undefined : process.argv[i + 1]; };
  const [designFile, exportFile] = process.argv.slice(2);
  if (!designFile || !exportFile) { console.error('usage: roundtrip.mjs <design.json> <exported.json> [--tolerance 2] [--state s] [--device Phone]'); process.exit(2); }
  const design = json(designFile);
  const device = arg('--device') ?? 'Phone';
  const entry = design.layouts ? design.layouts[arg('--state') ?? Object.keys(design.layouts)[0]] : design;
  const tree = perDevice(entry) ? entry[device] : entry;
  const diffs = diffRoundTrip(tree, json(exportFile), {
    tolerance: Number(arg('--tolerance') ?? 2), tokens: json(path.join(root, 'tools/figma/design/tokens.json')), sections: design.sections, device,
  });
  for (const d of diffs) console.log(`${d.path}: ${d.kind}: expected ${d.expected}, got ${d.actual}`);
  console.log(`${diffs.length} differences`);
  process.exit(diffs.length ? 1 : 0);
}

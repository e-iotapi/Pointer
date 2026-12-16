#!/usr/bin/env node
// Resolver: raw trees (exporter) -> resolved trees bound to design tokens, plus kit.json and report.json.
// Usage: node tools/figma/resolve.mjs <figma_out> [--components <components.json>]
import { createHash } from 'node:crypto';
import { mkdirSync, readdirSync, readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const loadJson = (p) => JSON.parse(readFileSync(p, 'utf8'));
export const loadTokens = () => loadJson(join(HERE, 'design/tokens.json'));

// ---------- stems ----------
const MODES = 'light|dark';
export function parseStem(stem) {
  let m = stem.match(new RegExp(`^sem_(${MODES})_(.+)_(\\d+)$`));
  if (m) return { screen: `sem_${m[2]}`, state: 'default', mode: m[1], width: +m[3] };
  m = stem.match(new RegExp(`^(.+?)__(.+)_(${MODES})_(\\d+)$`));
  if (m) return { screen: m[1], state: m[2], mode: m[3], width: +m[4] };
  m = stem.match(new RegExp(`^(.+)_(${MODES})_(\\d+)$`));
  if (m) return { screen: m[1], state: 'default', mode: m[2], width: +m[3] };
  throw new Error(`bad stem: ${stem}`);
}
export const deviceOf = (w) => (w < 600 ? 'Phone' : w < 1000 ? 'Tablet' : 'Desktop');

// ---------- token lookup ----------
const byte = (n) => Math.round(n * 255).toString(16).padStart(2, '0').toUpperCase();
const hex8 = (c) => (c.hex + byte(c.alpha ?? 1)).toUpperCase();
const norm = (h) => (h?.length === 7 ? h + 'FF' : h)?.toUpperCase();

function colourTable(tokens) {
  const rows = [];
  const { light, dark } = tokens.palette;
  for (const role of Object.keys(light)) rows.push({ name: `Colour/${role}`, role, l: hex8(light[role]), d: hex8(dark[role] ?? light[role]) });
  for (const g of Object.keys(tokens.gradeTones?.light ?? {}))
    for (const part of ['fill', 'text'])
      rows.push({ name: `Grade/${g}/${part}`, role: `grade:${g}:${part}`, l: hex8(tokens.gradeTones.light[g][part]), d: hex8(tokens.gradeTones.dark[g][part]) });
  return rows;
}

// Preferred role per paint slot when several roles share an exact (light, dark) pair.
const PREF = { text: ['text'], icon: ['text'], stroke: ['border'] };

function lookups(tokens) {
  const inv = (o) => Object.entries(o).map(([k, v]) => [k, v]);
  const t = tokens.typeScale;
  return {
    colours: colourTable(tokens),
    space: inv(tokens.space),
    radii: inv(tokens.radii),
    styles: Object.entries(t.styles),
    families: new Set([t.family, t.dartFamily]),
  };
}

const sameByte = (a, b) => {
  if (!a || !b || a.length !== 9 || b.length !== 9) return false;
  const dif = Math.abs(parseInt(a.slice(7), 16) - parseInt(b.slice(7), 16));
  return a.slice(0, 7) === b.slice(0, 7) && dif <= 1;
};

// ---------- pairing ----------
const kindOf = (n) => n.comp ?? n.t;
const dist = (a, b) => Math.abs(a.x - b.x) + Math.abs(a.y - b.y) + Math.abs(a.w_ - b.w_) + Math.abs(a.h - b.h);

function pairChildren(lc, dc) {
  const used = new Set();
  const pairs = lc.map((l) => {
    let best = -1, bd = Infinity;
    dc.forEach((d, i) => {
      if (used.has(i) || kindOf(d) !== kindOf(l)) return;
      const k = dist(l, d);
      if (k < bd) { bd = k; best = i; }
    });
    if (best >= 0) used.add(best);
    return best >= 0 ? dc[best] : null;
  });
  return { pairs, extraDark: dc.length - used.size };
}

const near = (a, b) => Math.abs((a ?? 0) - (b ?? 0)) < 0.6;
// ---------- same-class chains ----------
// A component can come as a chain of the same class (AppNav > AppNav > AppNav), one level deeper in dark than in light.
// A node whose only child is the same class at the same box merges into it: outer identity, inner paint and children.
// Same size, and the child sits at the parent's origin (its own 0,0 or the parent's x,y).
const sameBox = (a, b) => near(a.w_, b.w_) && near(a.h, b.h) && ((near(b.x, 0) && near(b.y, 0)) || (near(a.x, b.x) && near(a.y, b.y)));
export function collapseChains(n) {
  const same = (a, b) => a.c?.length === 1 && !b.slot?.length && (b.comp ?? b.w) === (a.comp ?? a.w) && (!b.comp || b.comp === a.comp) && sameBox(a, b);
  while (n.comp && n.c?.length === 1 && same(n, n.c[0])) {
    const k = n.c[0];
    const keep = {};
    for (const f of ['comp', 'props', 'src', 'slot', 'flex', 'fit', 'w', 'x', 'y']) if (n[f] !== undefined) keep[f] = n[f];
    const paint = {};
    for (const f of ['fill', 'gradient', 'stroke', 'shadow', 'radius', 'clip', 'opacity']) if (n[f] !== undefined && k[f] === undefined) paint[f] = n[f];
    n = { ...k, ...paint, ...keep };
  }
  if (n.c) n = { ...n, c: n.c.map(collapseChains) };
  return n;
}

// ---------- resolving ----------
export function resolvePair(light, dark, tokens = loadTokens(), screen = '') {
  light = collapseChains(light);
  if (dark) dark = collapseChains(dark);
  const L = lookups(tokens);
  const report = { nodes: 0, comps: 0, boundPaints: 0, rawPaints: 0, ties: 0, mismatch: [], rawText: [], rawColours: [] };
  const rawText = new Map(), rawCol = new Map();
  const note = (map, key, init, src) => {
    const e = map.get(key) ?? { ...init, count: 0, examples: [] };
    e.count++;
    if (e.examples.length < 5) e.examples.push(src);
    map.set(key, e);
  };

  const grades = new Set(Object.keys(tokens.gradeTones?.light ?? {}));
  // A grade chip prints its grade: the first text inside that is exactly a grade name settles a tie between grade tokens.
  const printed = (n) => (n.text && grades.has(n.text.s) ? n.text.s : (n.c ?? []).map(printed).find(Boolean));
  const bindColour = (lh, dh, slot, shadowed, path, grade, node) => {
    lh = norm(lh);
    if (!lh) return undefined;
    dh = norm(dh);
    const cands = L.colours.filter((r) => sameByte(r.l, lh) && (dh ? sameByte(r.d, dh) : true));
    if (!cands.length) {
      report.rawPaints++;
      note(rawCol, lh, { hex: lh }, path);
      return { hex: lh };
    }
    let pick = cands[0];
    if (cands.length > 1) {
      const pref = slot === 'frame' ? [...(cands.some((c) => c.role.startsWith('grade:')) && node && printed(node) ? [`grade:${printed(node)}:fill`] : []), ...(shadowed ? ['surfaceRaised', 'inverse'] : ['inverse'])] : [...(grade && (slot === 'text' || slot === 'icon') ? [`grade:${grade}:text`] : []), ...(PREF[slot] ?? [])];
      const hit = pref.map((p) => cands.find((c) => c.role === p)).find(Boolean);
      if (hit) pick = hit;
      report.ties++;
    }
    report.boundPaints++;
    return { v: pick.name };
  };

  const space = (n) => {
    const hit = typeof n === 'number' && L.space.find(([, v]) => v === n);
    return hit ? { v: `Space/${hit[0]}` } : n;
  };
  const radius = (n) => {
    const hit = typeof n === 'number' && n > 0 && L.radii.find(([, v]) => v === n);
    return hit ? { v: `Radii/${hit[0]}` } : n;
  };

  const walk = (l, d, path, up, grade) => {
    const src = l.src ?? up;
    const where = `${screen ? screen + ':' : ''}${src ?? path}`;
    report.nodes++;
    if (l.comp) report.comps++;
    if (d && (d.t !== l.t || kindOf(d) !== kindOf(l))) {
      report.mismatch.push(path);
      d = null;
    }
    const o = { ...l };
    const shadowed = !!l.shadow?.length;
    if (l.fill) o.fill = bindColour(l.fill, d?.fill, 'frame', shadowed, where, undefined, l);
    grade = o.fill?.v?.match(/^Grade\/(.+)\/fill$/)?.[1] ?? grade; // text inside a grade fill belongs to that grade
    if (l.stroke) o.stroke = { ...l.stroke, c: bindColour(l.stroke.c, d?.stroke?.c, 'stroke', false, where) };
    if (l.icon) o.icon = { ...l.icon, color: bindColour(l.icon.color, d?.icon?.color, 'icon', false, where, grade) };
    if (l.text) {
      o.text = { ...l.text, color: bindColour(l.text.color, d?.text?.color, 'text', false, where, grade) };
      if (l.text.spans) o.text.spans = l.text.spans.map((sp, i) => (sp.color ? { ...sp, color: bindColour(sp.color, d?.text?.spans?.[i]?.s === sp.s ? d.text.spans[i].color : undefined, 'text', false, where, grade) } : sp));
      const t = l.text;
      const s = L.styles.find(([, v]) => L.families.has(t.family) && v.fontSize === t.size && v.fontWeight === t.weight && Math.abs((v.letterSpacing ?? 0) - (t.ls ?? 0)) < 0.011);
      if (s) o.text.style = `Type/${s[0]}`;
      else note(rawText, `${t.size}/${t.weight}`, { size: t.size, weight: t.weight }, where);
    }
    if (l.layout) {
      o.layout = { ...l.layout };
      if (l.layout.gap !== undefined) o.layout.gap = space(l.layout.gap);
      if (l.layout.rowGap !== undefined) o.layout.rowGap = space(l.layout.rowGap);
      if (l.layout.pad) o.layout.pad = l.layout.pad.map(space);
    }
    if (l.radius) o.radius = l.radius.map(radius);
    if (l.c) {
      const dc = d?.c ?? [];
      const { pairs, extraDark } = pairChildren(l.c, dc);
      if (d && extraDark) report.mismatch.push(`${path}+dark`);
      o.c = l.c.map((c, i) => {
        if (d && !pairs[i]) report.mismatch.push(`${path}/c${i}`);
        return walk(c, pairs[i], `${path}/c${i}`, src, grade);
      });
    }
    if (l.comp) o.sig = sig(o);
    return o;
  };

  const tree = walk(light, dark ?? null, 'root', undefined);
  report.rawText = [...rawText.values()].sort((a, b) => b.size - a.size || b.weight - a.weight);
  report.rawColours = [...rawCol.values()];
  return { tree, report };
}

// ---------- signatures ----------
// Own structure only: node types, layout direction and alignment, bound token names, text styles,
// stroke/shadow presence, nested component classes. Not: raw hex, raw radius, pad, gap (a placed instance
// keeps its own), positions, sizes, text, glyphs, or any subtree whose slot names this component.
// Radius is never in it. `skip` is for merging and diagnosis: {tokens} drops all colour tokens, {outer} drops what the
// outer frame carries itself: fill, stroke, shadow, alignment.
const bound = (x) => (x?.v ? x.v : x?.hex ? 'raw' : '');
export function sig(node, skip = {}) {
  const cls = node.comp;
  const shape = (n, top) => {
    if (!top && n.comp) return `<${n.comp}>`;
    const tok = (x) => (skip.tokens ? '' : bound(x));
    const outer = top && skip.outer;
    const s = [n.t, n.layout?.dir ?? '', outer ? '' : n.layout?.main ?? '', outer ? '' : n.layout?.cross ?? '', outer ? '' : tok(n.fill), outer ? '' : n.stroke ? 'S' + tok(n.stroke.c) : '', outer ? '' : n.shadow?.length ? 'H' : '', tok(n.text?.color), tok(n.icon?.color), n.text ? n.text.style ?? 'rawtext' : ''];
    // Children that fill a slot of this component are data and drop out, but the node holding them keeps the slot's
    // field name, so a version with the slot filled differs from one without it.
    const slots = [...new Set((n.c ?? []).flatMap((c) => (c.slot ?? []).filter((x) => x.of === cls).map((x) => x.f)))].sort();
    // A run of identical siblings (rows of a list) counts once: how many there are is data, not design.
    const parts = (n.c ?? []).filter((c) => !(c.slot ?? []).some((x) => x.of === cls)).map((c) => shape(c, false)).filter((x, i, a) => i === 0 || x !== a[i - 1]);
    if (slots.length) parts.push(`{${slots.join(',')}}`);
    return `(${s.join('|')}${parts.join('')})`;
  };
  return createHash('sha1').update(shape(node, true)).digest('hex');
}

// Two folds. Same look, one variant: equal sig, other props -> the props of the most used.
// Same options, one variant: equal props that differ only in what the outer frame carries.
const fold = (vs, keyOf, fullest = false) => {
  const groups = new Map();
  for (const v of vs) (groups.get(keyOf(v)) ?? groups.set(keyOf(v), []).get(keyOf(v))).push(v);
  const remap = new Map();
  const variants = [...groups.values()].map((g) => {
    const best = g.reduce((a, b) => (b.uses.size > a.uses.size ? b : a));
    // Equal look: the sample is the fullest tree of the group, not the most used one's.
    const top = g.reduce((a, b) => (b.score > a.score ? b : a));
    const m = { ...best, uses: new Set(g.flatMap((v) => [...v.uses])), ...(fullest ? { tree: top.tree, score: top.score } : {}) };
    for (const v of g) remap.set(v, m);
    return m;
  });
  return { variants, remap };
};
export function mergeSameProps(vs, withRemap = false) {
  const a = fold(vs, (v) => v.sig, true);
  const b = fold(a.variants, (v) => JSON.stringify(v.props) + sig(v.tree, { outer: true }));
  const remap = new Map(vs.map((v) => [v, b.remap.get(a.remap.get(v))]));
  return withRemap ? { variants: b.variants, remap } : b.variants;
}

// ---------- variant names ----------
// Named by the props that differ between a component's variants, in field order; same props, different
// look: look=1, look=2 by use. One variant needs no name. Never screen names.
export function nameVariants(vs) {
  vs = vs.map((v) => ({ ...v, uses: v.uses.size }));
  vs.sort((a, b) => b.uses - a.uses); // stable: ties keep first-seen order
  const keys = [];
  for (const v of vs) for (const k of Object.keys(v.props)) if (!keys.includes(k)) keys.push(k);
  const val = (v, k) => v.props[k] ?? 'no'; // a prop missing on some nodes reads `no`
  const differing = keys.filter((k) => new Set(vs.map((v) => val(v, k))).size > 1);
  // Variants told apart by a Grade token are named after the grade, not look=N.
  const grade = (v) => v.tree.fill?.v?.match?.(/^Grade\/(.+)\/fill$/)?.[1];
  const byGrade = vs.every((v) => grade(v)) && new Set(vs.map(grade)).size > 1;
  const label = (v) => [...differing.map((k) => `${k}=${val(v, k)}`), ...(byGrade ? [`grade=${grade(v)}`] : [])].join(', ');
  const count = new Map();
  for (const v of vs) count.set(label(v), (count.get(label(v)) ?? 0) + 1);
  const needLook = [...count.values()].some((n) => n > 1); // then every variant carries `look`
  const next = new Map();
  return vs.map((v) => {
    const l = label(v);
    let name = l;
    if (needLook) {
      const n = (next.get(l) ?? 0) + 1;
      next.set(l, n);
      name = l ? `${l}, look=${n}` : `look=${n}`;
    }
    return { name: vs.length === 1 ? '' : name, sig: v.sig, props: v.props, uses: v.uses, tree: v.tree };
  });
}

// ---------- empty wrapper layers ----------
const walkAll = (n, f) => { f(n); (n.c ?? []).forEach((c) => walkAll(c, f)); };
const zero = (p) => !p || p.every((x) => x === 0);
const depthOf = (n) => 1 + Math.max(0, ...(n.c ?? []).map(depthOf));
// A plain frame with no paint, stroke, shadow, clip or padding whose only child is the same size at the same place
// adds nothing: the child takes its place and keeps the wrapper's slot, flex and fit. Page frames and components stay.
export function removeEmptyWrappers(tree, pages = new Set()) {
  let removed = 0;
  // Frames that carry a minimum, gaps or a scroll stay; so does a wrapper that is fixed on an axis where its child hugs.
  const keeps = (n, c) => n.min || n.scroll || n.layout?.gaps || [...(c.hug ?? '')].some((a) => !(n.hug ?? '').includes(a));
  const empty = (n) => n.t === 'frame' && !n.comp && !pages.has(n.w) && !keeps(n, n.c?.[0] ?? {}) && !n.fill && !n.gradient && !n.stroke && !n.shadow?.length && !n.clip && !n.image && zero(n.layout?.pad) && (n.opacity ?? 1) === 1 && n.c?.length === 1;
  const same = (n, c) => near(n.w_, c.w_) && near(n.h, c.h) && ((near(c.x, 0) && near(c.y, 0)) || (near(c.x, n.x) && near(c.y, n.y)));
  const fix = (n) => {
    n.c = n.c?.map((c) => {
      c = fix(c);
      if (n.scroll) return c; // a scroll frame keeps its content frame
      while (empty(c) && same(c, c.c[0])) {
        const k = c.c[0];
        k.x = c.x; k.y = c.y; // the child takes the wrapper's place
        if (c.slot) k.slot = [...c.slot, ...(k.slot ?? [])];
        for (const f of ['flex', 'fit']) if (c[f] !== undefined && k[f] === undefined) k[f] = c[f];
        c = k;
        removed++;
      }
      return c;
    });
    if (!n.c) delete n.c;
    return n;
  };
  fix(tree);
  return removed;
}

// A frame with no layout whose only child sits in its centre gets a centring layout (a letter in a circle).
// A child that fills the frame has nothing to centre.
export function centreSingles(tree) {
  let n = 0;
  walkAll(tree, (f) => {
    const k = f.c?.length === 1 ? f.c[0] : null;
    if (f.t !== 'frame' || f.layout || f.scroll || !k || (near(k.w_, f.w_) && near(k.h, f.h))) return;
    const sym = (a, size, kid) => near(a, size - kid - a);
    if (sym(k.x, f.w_, k.w_) && sym(k.y, f.h, k.h)) { f.layout = { dir: 'row', main: 'center', cross: 'center' }; n++; }
  });
  return n;
}

// ---------- text property names ----------
// The texts a component draws itself, in order: nested components own theirs.
// A subtree that fills a slot of the component is the caller's content, not the component's own.
const ownTexts = (top) => {
  const out = [];
  const go = (n, isTop) => { if (!isTop && (n.comp || (n.slot ?? []).some((x) => x.of === top.comp))) return; if (n.text) out.push(n); (n.c ?? []).forEach((c) => go(c, false)); };
  go(top, true);
  return out;
};
// A text with no field name becomes a property only when it is the same place (count and order of the
// component's own texts) in every version; the names are text, text 2... (never one a field already has).
// Returns the names by place, or [] when no place qualifies.
export function placeNames(variants) {
  const lists = variants.map((v) => ownTexts(v.tree));
  const n = lists[0]?.length ?? 0;
  if (!n || lists.some((l) => l.length !== n)) return [];
  const taken = new Set(lists.flat().map((t) => t.prop).filter(Boolean));
  let k = 0;
  return Array.from({ length: n }, (_, i) => {
    if (lists.some((l) => l[i].prop)) return null;
    let nm;
    do nm = ++k === 1 ? 'text' : `text ${k}`; while (taken.has(nm));
    return nm;
  });
}

// ---------- kit.json texts ----------
// Doc comments to plain words: no brackets, backticks or section references.
export const plainDoc = (d = '') => d
  .replace(/\s*\([^)]*(?:§|\.md|\bN\d+\b)[^)]*\)/g, '')
  .replace(/\s*§[\w.]+/g, '')
  .replace(/\[([^\]]*)\]/g, '$1')
  .replace(/`/g, '')
  .replace(/\s+([.,;:])/g, '$1')
  .replace(/\s+/g, ' ')
  .trim();
// One plain sentence of at most 90 characters: the first sentence, cut at a clause or word.
export const hintOf = (doc = '') => {
  const first = plainDoc(doc).match(/^.*?[.!?](?=\s|$)/)?.[0] ?? plainDoc(doc);
  if (first.length <= 90) return first;
  const cut = first.slice(0, 90);
  const clause = Math.max(cut.lastIndexOf(', '), cut.lastIndexOf('; '), cut.lastIndexOf(': '));
  return (clause > 40 ? cut.slice(0, clause) : cut.slice(0, cut.lastIndexOf(' '))).replace(/[\s,;:]+$/, '') + '.';
};

// The text fields that become Figma text properties: every text with a `prop`, unless it is the only text
// of GradeChip or TagBadge and differs per variant (a grade letter, a tag word): then it is variant content.
// Every other widget (a button's words) is a property: the owner changes it in the sidebar.
const PER_VARIANT = new Set(['GradeChip', 'TagBadge']);
export function textProps(variants, cls) {
  const own = variants.map((v) => ownTexts(v.tree));
  const onlyText = own.every((l) => l.length <= 1);
  const values = new Map();
  for (const l of own) for (const n of l) if (n.prop) (values.get(n.prop) ?? values.set(n.prop, new Set()).get(n.prop)).add(n.text.s);
  return [...values].filter(([, vals]) => !(PER_VARIANT.has(cls) && onlyText && variants.length > 1 && vals.size > 1)).map(([k]) => k);
}

// Plain names for the feature folders; student features first, admin last.
const AREAS = [['semester', 'Marks & grades: semester'], ['marks', 'Marks & grades: marks'], ['stats', 'Stats'], ['calendar', 'Calendar'], ['reviews', 'Reviews'], ['resources', 'Resources'], ['more', 'More'], ['offshoot', 'Offshoot']];
const words = (x) => x.replace(/\.dart$/, '').replace(/_/g, ' ');
export const featureLabel = (file) => {
  const m = file.match(/lib\/(features|admin)\/([^/]+)/);
  if (!m) return 'Other';
  if (m[1] === 'admin') return `Admin: ${words(m[2])}`;
  return AREAS.find(([k]) => k === m[2])?.[1] ?? words(m[2]).replace(/^./, (c) => c.toUpperCase());
};
export const featureOrder = (labels) => {
  const rank = (l) => (l.startsWith('Admin: ') ? 2 : AREAS.some((a) => a[1] === l) ? 0 : 1);
  const idx = (l) => AREAS.findIndex((a) => a[1] === l);
  return [...new Set(labels)].sort((a, b) => rank(a) - rank(b) || (rank(a) === 0 ? idx(a) - idx(b) : a.localeCompare(b)));
};

// ---------- whole folder ----------

export function resolveAll(outDir, { tokens = loadTokens(), components, sections } = {}) {
  components ??= loadJson(join(HERE, 'design/components.json'));
  sections ??= loadJson(join(HERE, 'design/sections.json'));
  const tdir = join(outDir, 'trees');
  const groups = new Map();
  for (const f of readdirSync(tdir).filter((x) => x.endsWith('.json')).sort()) {
    const p = parseStem(f.slice(0, -5));
    const key = `${p.screen}\u0000${p.state}\u0000${deviceOf(p.width)}`;
    const g = groups.get(key) ?? { screen: p.screen, state: p.state, device: deviceOf(p.width) };
    g[p.mode] = loadJson(join(tdir, f));
    groups.set(key, g);
  }

  const rdir = join(outDir, 'resolved');
  mkdirSync(rdir, { recursive: true });
  const report = { screens: {}, rawText: [], rawColours: [], ties: 0, mismatch: [], layersRemoved: 0 };
  const merge = (list, add, keyOf) => {
    for (const a of add) {
      const e = list.find((x) => keyOf(x) === keyOf(a));
      if (e) { e.count += a.count; for (const s of a.examples) if (e.examples.length < 5) e.examples.push(s); }
      else list.push({ ...a, examples: [...a.examples] });
    }
  };
  const srcFile = (n) => (n.src ?? '').split(':')[0];
  // Private classes (_Name) live in one file, so name + file is their identity; other classes are known by name.
  const ent = (n) => components[n.comp]?.find((e) => e.file === srcFile(n)) ?? components[n.comp]?.[0];
  const idOf = (n) => (n.comp.startsWith('_') ? `${n.comp}@${srcFile(n)}` : n.comp);
  const fileOfNode = (n) => ent(n)?.file ?? srcFile(n);
  const isScreen = (g) => !/^(kit|tpl)_/.test(g.screen);
  const PAGE_PARTS = new Set(['PageFrame', 'StatsScreen', 'ResponsiveScaffold']);
  // A page covers the whole screen, or wraps PageFrame/StatsScreen/ResponsiveScaffold (directly, or down a chain of only children).
  const wrapsPage = (n) => (n.c ?? []).some((c) => PAGE_PARTS.has(c.comp ?? c.w) || (n.c.length === 1 && wrapsPage(c)));
  const isPage = (n, root) => n.w_ >= root.w_ - 1 && n.h >= root.h - 1 || wrapsPage(n);

  // Pass 1: resolve every tree and count where each class appears. Pages are judged on real screens only.
  const ids = new WeakMap(), info = new Map(); // node -> id; id -> {file, ent, kit}
  const entries = [], pages = new Set(), screensOf = new Map(), perTree = new Map();
  for (const g of groups.values()) {
    const tag = `${g.screen}.${g.state}.${g.device}`;
    if (!g.light) { report.mismatch.push(`${tag}: no light tree`); continue; }
    const { tree, report: r } = resolvePair(g.light, g.dark ?? null, tokens, g.screen);
    entries.push({ g, tag, tree });
    report.ties += r.ties;
    report.mismatch.push(...r.mismatch.map((m) => `${tag}:${m}`));
    merge(report.rawText, r.rawText, (x) => `${x.size}/${x.weight}`);
    merge(report.rawColours, r.rawColours, (x) => x.hex);
    const s = (report.screens[g.screen] ??= { nodes: 0, comps: 0, boundPaints: 0, rawPaints: 0 });
    for (const k of ['nodes', 'boundPaints', 'rawPaints']) s[k] += r[k];
    const here = new Map();
    walkAll(tree, (n) => {
      if (!n.comp) return;
      const id = idOf(n);
      ids.set(n, id);
      const e = ent(n);
      const file = fileOfNode(n);
      if (!info.has(id)) info.set(id, { cls: n.comp, file, ent: e, kit: !!e?.kit && !(n.comp.startsWith('_') && file.startsWith('lib/shared/')), src: n.src });
      if (info.get(id).kit) return;
      if (isScreen(g) && isPage(n, tree)) pages.add(id);
      here.set(id, (here.get(id) ?? 0) + 1);
    });
    if (isScreen(g)) for (const [id, k] of here) {
      (screensOf.get(id) ?? screensOf.set(id, new Set()).get(id)).add(g.screen);
      perTree.set(id, Math.max(perTree.get(id) ?? 0, k));
    }
  }
  // Components: the kit; other lib/shared widgets (never private ones); other classes on 2+ screens or used 2+ times on one.
  const isShared = (id) => { const i = info.get(id); return !i.kit && i.file.startsWith('lib/shared/') && !i.cls.startsWith('_') && !pages.has(id); };
  const isComp = (id) => {
    const i = info.get(id);
    if (i.cls.startsWith('_') && i.file.startsWith('lib/shared/')) return false;
    return i.kit || isShared(id) || (!pages.has(id) && ((screensOf.get(id)?.size ?? 0) >= 2 || (perTree.get(id) ?? 0) >= 2));
  };

  // Pass 2: everything else is a plain named frame; signatures follow; harvest variants.
  const seen = new Map(); // id -> {variants:Map<sig+props,{...}>}
  for (const { g, tag, tree } of entries) {
    // A class that is no component any more: its texts lose the field name they had there.
    walkAll(tree, (n) => { if (n.comp && !isComp(ids.get(n))) { for (const t of ownTexts(n)) delete t.prop; delete n.comp; delete n.sig; delete n.props; } });
    const s = report.screens[g.screen];
    const before = depthOf(tree);
    report.layersRemoved += removeEmptyWrappers(tree, new Set([...pages].map((id) => info.get(id).cls)));
    centreSingles(tree);
    s.depthBefore = Math.max(s.depthBefore ?? 0, before);
    s.depthAfter = Math.max(s.depthAfter ?? 0, depthOf(tree));
    walkAll(tree, (n) => {
      if (!n.comp) return;
      s.comps++;
      n.sig = sig(n);
      const id = ids.get(n);
      const e = seen.get(id) ?? { variants: new Map() };
      const key = n.sig + JSON.stringify(n.props ?? {}); // same look but other options is another variant
      if (!e.variants.has(key)) e.variants.set(key, { sig: n.sig, props: n.props ?? {}, uses: new Set(), tree: n, score: -1 });
      const v = e.variants.get(key);
      // The sample: at natural size (hug) first; then a real Phone screen, then the gallery, then a wider real screen.
      // Before all that: the sample that fills the most slots (StatsBody's pinned card).
      const filled = new Set();
      walkAll(n, (m) => (m.slot ?? []).forEach((x) => x.of === n.comp && filled.add(x.f)));
      // Then the tree with the most own boxes (a nested component counts as one, slot content not at all): a placed widget can hide a box, never add one.
      const own = (m) => 1 + (m.c ?? []).reduce((a, c) => a + (c.comp ? 1 : (c.slot ?? []).some((x) => x.of === n.comp) ? 0 : own(c)), 0);
      // A real multi-line sample beats a one-line gallery one that hugs (Note): the width must bind and wrap.
      const multi = ownTexts(n).some((t) => t.text.lines > 1) ? 5 : 0;
      const score = filled.size * 1e6 + own(n) * 1e3 + multi + (n.hug?.includes('w') ? 4 : 0) + (isScreen(g) ? (g.device === 'Phone' ? 3 : 1) : 2);
      if (score > v.score) { v.tree = n; v.score = score; }
      v.uses.add(`${g.screen}.${g.state}`);
      seen.set(id, e);
    });
  }
  // Merge same-option variants first, then point every placed node at the surviving signature.
  const merged = new Map();
  for (const [id, e] of seen) {
    const all = [...e.variants.values()];
    const { variants, remap } = mergeSameProps(all, true);
    merged.set(id, variants);
    for (const v of all) v.remapTo = remap.get(v);
  }
  for (const { tree } of entries) walkAll(tree, (n) => {
    if (!n.comp) return;
    const v = seen.get(ids.get(n)).variants.get(n.sig + JSON.stringify(n.props ?? {}));
    n.sig = v.remapTo.sig;
  });
  const names = new Map([...merged].map(([id, vs]) => [id, placeNames(vs)]));
  for (const { tree } of entries) walkAll(tree, (n) => {
    const nm = n.comp && names.get(ids.get(n));
    const tx = nm?.length ? ownTexts(n) : [];
    if (tx.length === nm?.length) tx.forEach((t, i) => { if (nm[i] && !t.prop) t.prop = nm[i]; });
  });
  report.rawText.sort((a, b) => b.size - a.size || b.weight - a.weight);
  report.pages = [...pages].map((id) => info.get(id).cls).sort();

  // kit.json
  const list = [];
  for (const [id, e] of seen) {
    const i = info.get(id);
    const kit = i.kit || isShared(id);
    const section = sections[i.cls] ?? (i.file.startsWith('lib/shared/sheets/') ? 'Sheets' : undefined);
    if (kit && !section) throw new Error(`kit class ${i.cls} has no section in design/sections.json`);
    const folder = i.file.match(/lib\/(?:features|admin)\/([^/]+)/)?.[1] ?? 'other';
    const variants = nameVariants(merged.get(id));
    const doc = plainDoc(i.ent?.doc ?? '');
    list.push({ id, cls: i.cls.replace(/^_/, ''), section: kit ? section : `Feature parts/${folder}`, label: kit ? section : featureLabel(i.file), hint: hintOf(i.ent?.doc ?? ''), file: i.file, doc, kit, slots: i.ent?.slots ?? [], textProps: textProps(variants, i.cls), variants });
  }
  // Two components with one shown name in a section: add the file name.
  const taken = new Map();
  for (const c of list) taken.set(`${c.section}|${c.cls}`, (taken.get(`${c.section}|${c.cls}`) ?? 0) + 1);
  for (const c of list) if (taken.get(`${c.section}|${c.cls}`) > 1) c.cls += ` (${c.file.split('/').pop().replace(/\.dart$/, '')})`;
  // leaf components first: a class comes after every class nested in its variants.
  const byId = new Map(list.map((c) => [c.id, c]));
  const out = [], done = new Set();
  const visit = (c) => {
    if (done.has(c.id)) return;
    done.add(c.id);
    for (const v of c.variants) walkAll(v.tree, (n) => { if (n !== v.tree && n.comp && byId.has(ids.get(n))) visit(byId.get(ids.get(n))); });
    out.push(c);
  };
  list.sort((a, b) => a.cls.localeCompare(b.cls)).forEach(visit);

  // Every placed signature must exist in kit.json.
  const have = new Map(out.map((c) => [c.id, new Set(c.variants.map((v) => v.sig))]));
  const missing = [];
  for (const { tag, tree } of entries) walkAll(tree, (n) => {
    if (n.comp && !have.get(ids.get(n))?.has(n.sig)) missing.push(`${tag}: ${n.comp} sig ${String(n.sig).slice(0, 8)}`);
  });
  if (missing.length) {
    const err = new Error(`${missing.length} placed components have a sig that is not in kit.json:\n${missing.slice(0, 50).join('\n')}`);
    err.missing = missing;
    throw err;
  }

  // A card must never hold its own content mark (collapseChains folding): fail loudly.
  const own = [];
  for (const { tag, tree } of entries) walkAll(tree, (n) => {
    if (n.comp && (n.slot ?? []).some((x) => x.of === n.comp)) own.push(`${tag}: ${n.comp}`);
  });
  if (own.length) throw new Error(`${own.length} comp nodes carry a slot mark of their own class:\n${own.slice(0, 20).join('\n')}`);

  // Name nodes by the shown name, then write the screen files.
  const shown = new Map(out.map((c) => [c.id, c.cls]));
  const byName = new Map();
  for (const c of out) (byName.get(c.id.split('@')[0]) ?? byName.set(c.id.split('@')[0], []).get(c.id.split('@')[0])).push(c.cls);
  for (const { g, tag, tree } of entries) {
    walkAll(tree, (n) => {
      if (n.comp) n.comp = shown.get(ids.get(n));
      for (const sl of n.slot ?? []) if (byName.get(sl.of)?.length === 1) sl.of = byName.get(sl.of)[0];
    });
    writeFileSync(join(rdir, `${tag}.json`), JSON.stringify({ screen: g.screen, state: g.state, device: g.device, tree }));
  }
  for (const c of out) delete c.id;

  report.featureParts = out.filter((c) => !c.kit).length;
  // Components with more than 8 variants, and what splits them: how many would remain without each ingredient.
  report.manyVariants = out.filter((c) => c.variants.length > 8).map((c) => {
    const n = (skip) => new Set(c.variants.map((v) => sig(v.tree, skip))).size;
    const looks = c.variants.filter((v) => /look=/.test(v.name)).length;
    const propKeys = [...new Set(c.variants.flatMap((v) => Object.keys(v.props)))].filter((k) => new Set(c.variants.map((v) => v.props[k] ?? 'no')).size > 1);
    return { cls: c.cls, variants: c.variants.length, reason: `props differing: ${propKeys.join(', ') || 'none'}; without colour tokens and radius ${n({ tokens: true })}; ${looks} told apart only by look` };
  });
  writeFileSync(join(rdir, 'kit.json'), JSON.stringify({ featureOrder: featureOrder(out.filter((c) => !c.kit).map((c) => c.label)), components: out }, null, 1));
  writeFileSync(join(rdir, 'report.json'), JSON.stringify(report, null, 1));
  return { report, kit: out };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [dir, ...rest] = process.argv.slice(2);
  const opt = (k) => { const i = rest.indexOf(k); return i >= 0 && existsSync(rest[i + 1]) ? loadJson(rest[i + 1]) : undefined; };
  if (!dir) { console.error('usage: resolve.mjs <figma_out> [--components file] [--sections file]'); process.exit(2); }
  let res;
  try { res = resolveAll(dir, { components: opt('--components'), sections: opt('--sections') }); } catch (e) { console.error(e.message); process.exit(1); }
  const { report, kit } = res;
  for (const [s, v] of Object.entries(report.screens)) console.log(`${s}: ${v.boundPaints}/${v.boundPaints + v.rawPaints} paints bound`);
  console.log(`kit: ${kit.length} components, rawText: ${report.rawText.length} groups, mismatch: ${report.mismatch.length}`);
}

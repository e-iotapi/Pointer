// Runs inside use_figma as the body of `new Function('figma','data', lib)`.
// With no data it returns PB; with {kind,data} it runs that batch.
const FONT_STYLE = { 400: 'Regular', 500: 'Medium', 600: 'SemiBold', 700: 'Bold', 800: 'ExtraBold' };
const FAMILY = { MontserratFull: 'Montserrat' };
// Figma has no around/evenly: they fall back to SPACE_BETWEEN and are counted (approxJustify).
const MAIN = { start: 'MIN', center: 'CENTER', end: 'MAX', between: 'SPACE_BETWEEN', spaceBetween: 'SPACE_BETWEEN', spaceAround: 'SPACE_BETWEEN', spaceEvenly: 'SPACE_BETWEEN' };
const CROSS = { start: 'MIN', center: 'CENTER', end: 'MAX', stretch: 'MIN', baseline: 'BASELINE' };
const DEFAULT_RE = /^(Frame|Rectangle|Group|Vector|Ellipse|Line|Polygon|Star|Component|Instance|Section|Slice|Boolean)( \d+)?$/;
const isDefaultName = (n) => DEFAULT_RE.test(n);
const num = (x) => (typeof x === 'number' ? x : 0);
let CTX = null;

// `l` is a resolved tree's `layout` object. {v} gaps/pads give 0 here and are bound later.
function layoutProps(l) {
  if (!l) return { layoutMode: 'NONE' };
  const p = l.pad || [0, 0, 0, 0];
  return {
    layoutMode: l.dir === 'row' ? 'HORIZONTAL' : 'VERTICAL',
    primaryAxisAlignItems: MAIN[l.main] || 'MIN',
    counterAxisAlignItems: CROSS[l.cross] || 'MIN',
    itemSpacing: num(l.gap),
    paddingTop: num(p[0]), paddingRight: num(p[1]), paddingBottom: num(p[2]), paddingLeft: num(p[3]),
  };
}
function hexRGBA(h) {
  h = h.replace('#', '');
  const g = (i) => parseInt(h.substr(i, 2), 16) / 255;
  return { r: g(0), g: g(2), b: g(4), a: h.length >= 8 ? g(6) : 1 };
}
// -> {paint, bound}. {v} binds to the variable; {hex} stays a raw solid.
function paintFor(p, ctx) {
  if (p.v) {
    const v = ctx.vars[p.v];
    if (!v) throw new Error('missing variable ' + p.v);
    // Figma keeps the colour it is given next to the binding, and does not refresh it on an existing node:
    // a black base would render black on every re-run. Start from the variable's own value.
    const base = { type: 'SOLID', color: colorOf(v, ctx) || { r: 0, g: 0, b: 0 } };
    return { paint: figma.variables.setBoundVariableForPaint(base, 'color', v), bound: true };
  }
  const c = hexRGBA(p.hex);
  return { paint: { type: 'SOLID', color: { r: c.r, g: c.g, b: c.b }, opacity: c.a }, bound: false };
}
function colorOf(v, ctx, depth = 0) {
  const val = v.valuesByMode && v.valuesByMode[ctx.defMode[v.variableCollectionId]];
  if (!val || depth > 8) return null;
  if (val.type === 'VARIABLE_ALIAS') return ctx.byId[val.id] ? colorOf(ctx.byId[val.id], ctx, depth + 1) : null;
  return { r: val.r, g: val.g, b: val.b };
}
const shadowEffects = (t) => (t.shadow || []).map((s) => ({ type: 'DROP_SHADOW', color: hexRGBA(s.c), offset: { x: s.x, y: s.y }, radius: s.blur, spread: s.spread || 0, visible: true, blendMode: 'NORMAL' }));
function gradientPaint(g) {
  const a = ((g.angle || 0) * Math.PI) / 180, c = Math.cos(a), s = Math.sin(a);
  return {
    type: 'GRADIENT_LINEAR',
    gradientStops: g.stops.map(([position, hex]) => ({ position, color: hexRGBA(hex) })),
    gradientTransform: [[c, s, 0.5 - 0.5 * c - 0.5 * s], [-s, c, 0.5 + 0.5 * s - 0.5 * c]],
  };
}

async function context() {
  const vars = {}, styles = {};
  const byId = {}, defMode = {};
  for (const v of await figma.variables.getLocalVariablesAsync()) { vars[v.name] = v; byId[v.id] = v; }
  for (const c of await figma.variables.getLocalVariableCollectionsAsync()) defMode[c.id] = c.defaultModeId;
  for (const s of await figma.getLocalTextStylesAsync()) styles[s.name] = s;
  CTX = { vars, byId, defMode, styles, sigs: null, fonts: new Set() };
  for (const w of Object.keys(FONT_STYLE)) await ensureFont('Montserrat', FONT_STYLE[w]);
  await ensureFont('Inter', 'Regular');
  for (const s of Object.values(styles)) await ensureFont(s.fontName.family, s.fontName.style);
  return CTX;
}
async function ensureFont(family, style) {
  const k = family + '|' + style;
  if (CTX.fonts.has(k)) return true;
  try { await figma.loadFontAsync({ family, style }); CTX.fonts.add(k); return true; } catch (e) { return false; }
}
const getCtx = async () => CTX || (await context());
const pageByPrefix = (p) => figma.root.children.find((x) => x.name.startsWith(p));

// Components are found by the `sig:` line of their description, on page 01 (icons) and 02 (the kit).
async function sigIndex(ctx) {
  if (ctx.sigs) return ctx.sigs;
  const prev = figma.currentPage;
  ctx.sigs = new Map();
  for (const p of ['01', '02']) {
    const page = pageByPrefix(p);
    if (!page) continue;
    await figma.setCurrentPageAsync(page);
    for (const c of page.findAllWithCriteria({ types: ['COMPONENT'] })) {
      const m = /(?:^|\n)sig:(\S+)/.exec(c.description || '');
      if (m) ctx.sigs.set(m[1], c);
    }
  }
  await figma.setCurrentPageAsync(prev);
  return ctx.sigs;
}

function bindNum(node, field, v, ctx, st) {
  if (v && typeof v === 'object' && v.v) { if (ctx.vars[v.v]) { node.setBoundVariable(field, ctx.vars[v.v]); st.boundPaints++; } }
}
function applyStyle(n, t, ctx, st) {
  const paints = [];
  if (t.fill) { const r = paintFor(t.fill, ctx); paints.push(r.paint); r.bound ? st.boundPaints++ : st.rawPaints++; }
  if (t.gradient) { paints.push(gradientPaint(t.gradient)); st.rawPaints++; }
  n.fills = paints;
  n.strokes = [];
  if (t.stroke) {
    const r = paintFor(t.stroke.c, ctx);
    n.strokes = [r.paint]; n.strokeWeight = t.stroke.w; r.bound ? st.boundPaints++ : st.rawPaints++;
  }
  if (t.radius) {
    const f = ['topLeftRadius', 'topRightRadius', 'bottomRightRadius', 'bottomLeftRadius'];
    t.radius.forEach((r, i) => { n[f[i]] = num(r); bindNum(n, f[i], r, ctx, st); });
  }
  n.effects = shadowEffects(t);
  n.clipsContent = !!t.clip;
  if (t.opacity != null) n.opacity = t.opacity;
  if (t.layout) {
    if (t.layout.main === 'spaceAround' || t.layout.main === 'spaceEvenly') st.approxJustify++;
    Object.assign(n, layoutProps(t.layout));
    bindNum(n, 'itemSpacing', t.layout.gap, ctx, st);
    ['paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft'].forEach((f, i) => bindNum(n, f, (t.layout.pad || [])[i], ctx, st));
  } else n.layoutMode = 'NONE';
}
const size = (n, t) => { if (t.w_ > 0 && t.h > 0) n.resize(t.w_, t.h); };

// Place a built node in its parent: absolute position, or FILL when it stretches.
function fit(n, t, parent, pt) {
  const pl = parent.layoutMode;
  if (!pl || pl === 'NONE') { if (t.x != null) { n.x = t.x; n.y = t.y; } return; }
  if (!pt || !pt.layout || n.type === 'SLOT') return;
  const row = pt.layout.dir === 'row', pad = pt.layout.pad || [0, 0, 0, 0];
  const inner = (row ? pt.h - num(pad[0]) - num(pad[2]) : pt.w_ - num(pad[1]) - num(pad[3]));
  const mine = row ? t.h : t.w_;
  if (pt.layout.cross === 'stretch' || (mine > 0 && inner > 0 && mine >= inner - 0.5)) {
    try { row ? (n.layoutSizingVertical = 'FILL') : (n.layoutSizingHorizontal = 'FILL'); } catch (e) { /* not fillable */ }
  }
}

const slotOf = (t, cls) => (t.slot || []).find((s) => s.of === cls);
function slotNodes(t, cls, out) {
  for (const c of t.c || []) {
    const s = slotOf(c, cls);
    if (s) (out[s.f] = out[s.f] || []).push(c); else slotNodes(c, cls, out);
  }
  return out;
}
function collectTexts(t, out) {
  for (const c of t.c || []) {
    if (c.slot && c.slot.length) continue;
    if (c.comp) continue; // nested instances keep their defaults
    if (c.t === 'text') out.push(c); else collectTexts(c, out);
  }
  return out;
}

async function buildText(t, parent, ctx, st, opts, pt) {
  const tx = t.text, n = figma.createText();
  parent.appendChild(n);
  const style = tx.style && ctx.styles[tx.style];
  const fam = FAMILY[tx.family] || tx.family || 'Montserrat', fs = FONT_STYLE[tx.weight] || 'Regular';
  if (style) n.fontName = style.fontName;
  else if (await ensureFont(fam, fs)) n.fontName = { family: fam, style: fs };
  else st.fontFailed.push(fam + ' ' + fs); // stays on the default font, but never silently
  n.characters = tx.s;
  if (style) await n.setTextStyleIdAsync(style.id);
  else {
    n.fontSize = tx.size;
    if (tx.ls) n.letterSpacing = { value: tx.ls, unit: 'PIXELS' };
    if (tx.lh) n.lineHeight = tx.lh < 5 ? { value: tx.lh * 100, unit: 'PERCENT' } : { value: tx.lh, unit: 'PIXELS' };
  }
  if (tx.align) n.textAlignHorizontal = String(tx.align).toUpperCase();
  if (tx.color) { const r = paintFor(tx.color, ctx); n.fills = [r.paint]; r.bound ? st.boundPaints++ : st.rawPaints++; }
  if (t.w_ > 0) {
    const lineH = (tx.size || 14) * (tx.lh && tx.lh < 5 ? tx.lh : 1.3);
    const col = pt && pt.layout && pt.layout.dir !== 'row', pad = (pt && pt.layout && pt.layout.pad) || [0, 0, 0, 0];
    const fills = col && (pt.layout.cross === 'stretch' || t.w_ >= pt.w_ - num(pad[1]) - num(pad[3]) - 0.5);
    // a one-line label that does not fill its parent hugs its content, so a longer override is not cut off
    if (t.h <= lineH * 1.5 && !fills && !/\n/.test(tx.s)) n.textAutoResize = 'WIDTH_AND_HEIGHT';
    else { n.textAutoResize = 'HEIGHT'; n.resize(t.w_, n.height || t.h || 1); }
  }
  if (t.src) n.annotations = [{ label: 'src: ' + t.src }];
  n.name = tx.s.length > 40 ? tx.s.slice(0, 40) : tx.s;
  if (opts && opts.texts) opts.texts.push({ n, prop: t.prop });
  return n;
}

async function buildIcon(t, parent, ctx, st) {
  const cp = t.icon.cp, comp = (await sigIndex(ctx)).get('icon-' + cp);
  let n;
  if (comp) { n = comp.createInstance(); st.instances++; parent.appendChild(n); n.name = 'icon ' + cp; }
  else { // never a guessed glyph: Flutter's codepoints are not Figma's
    st.missingIcons.push(cp);
    n = figma.createFrame(); parent.appendChild(n); size(n, t); n.fills = []; n.name = 'icon ' + cp + ' (missing)';
  }
  if (t.src) n.annotations = [{ label: 'src: ' + t.src }];
  return n;
}

const sigOf = (c) => { const m = c && /(?:^|\n)sig:(\S+)/.exec(c.description || ''); return m && m[1]; };
// Figma does not keep insertion order in property maps and appends '#id' to keys, so look TEXT keys up by name.
const textKeys = (o) => Object.fromEntries(Object.keys(o).filter((k) => o[k].type === 'TEXT').map((k) => [k.split('#')[0], k]));
// A text's property name is its `prop`, else text, text 2, text 3 in order.
function propNames(props) { let n = 0; return props.map((p) => p || (++n === 1 ? 'text' : 'text ' + n)); }
const same = (a, b) => Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b) < 0.01 && Math.abs((a.opacity ?? 1) - (b.opacity ?? 1)) < 0.01;
// Fill, stroke colour and radius differ per placement: set them on the instance. A bound colour stays bound
// (a different {v} becomes a bound override); a bound colour in the main is never replaced by a raw one.
function overrides(tc, ic, st, ctx) {
  const want = (p) => (p && (p.hex || (p.v && ctx.vars[p.v])) ? paintFor(p, ctx) : null);
  const set = (prop, w) => {
    const cur = (ic[prop] || [])[0], curId = cur && cur.boundVariables && cur.boundVariables.color && cur.boundVariables.color.id;
    if (!w) return;
    if (w.bound) { if (curId === w.paint.boundVariables.color.id) return; }
    else if (curId || (cur && cur.type === 'SOLID' && same({ ...cur.color, opacity: cur.opacity }, { ...w.paint.color, opacity: w.paint.opacity }))) return;
    ic[prop] = [w.paint]; st.overrides++;
  };
  const fillT = tc.t === 'text' ? tc.text && tc.text.color : tc.fill;
  if (ic.type !== 'SLOT' && ic.type !== 'INSTANCE' || tc.comp) set('fills', want(fillT));
  // the outer frame of a placed component: stroke, shadow, clip and alignment may all differ from its main
  const outer = ic.type !== 'TEXT' && ic.type !== 'SLOT' && (tc.comp || tc.t === 'frame');
  if (outer) {
    if (tc.comp && !tc.fill && !tc.gradient && ic.fills && ic.fills.length) { ic.fills = []; st.overrides++; }
    if (tc.stroke) {
      set('strokes', want(tc.stroke.c));
      if (ic.strokeWeight !== tc.stroke.w) { ic.strokeWeight = tc.stroke.w; st.overrides++; }
    } else if (ic.strokes && ic.strokes.length) { ic.strokes = []; st.overrides++; }
    const wantFx = shadowEffects(tc), haveFx = (ic.effects || []).filter((e) => e.type === 'DROP_SHADOW');
    const fxSame = wantFx.length === haveFx.length && wantFx.every((w, i) => haveFx[i].offset.x === w.offset.x && haveFx[i].offset.y === w.offset.y && haveFx[i].radius === w.radius && (haveFx[i].spread || 0) === w.spread && same({ ...haveFx[i].color, opacity: haveFx[i].color.a }, { ...w.color, opacity: w.color.a }));
    if (!fxSame) { ic.effects = wantFx; st.overrides++; }
    if ('clipsContent' in ic && ic.clipsContent !== !!tc.clip) { ic.clipsContent = !!tc.clip; st.overrides++; }
  }
  if (tc.layout && ic.layoutMode && ic.layoutMode !== 'NONE') {
    // pad and gap are per placement too; Figma lets an instance (and its nested layers) override them
    const pad = tc.layout.pad || [], lp = layoutProps(tc.layout);
    ['primaryAxisAlignItems', 'counterAxisAlignItems'].forEach((field) => { if (ic[field] !== lp[field]) { ic[field] = lp[field]; st.overrides++; } });
    [['itemSpacing', tc.layout.gap], ['paddingTop', pad[0]], ['paddingRight', pad[1]], ['paddingBottom', pad[2]], ['paddingLeft', pad[3]]].forEach(([field, v]) => {
      if (v && typeof v === 'object') {
        const variable = ctx.vars[v.v], cur = ic.boundVariables && ic.boundVariables[field];
        if (variable && !(cur && cur.id === variable.id)) { ic.setBoundVariable(field, variable); st.overrides++; }
      } else if (typeof v === 'number' && ic[field] !== v) { ic[field] = v; st.overrides++; }
    });
  }
  if (tc.radius && 'topLeftRadius' in ic) {
    const f = ['topLeftRadius', 'topRightRadius', 'bottomRightRadius', 'bottomLeftRadius'];
    tc.radius.forEach((r, i) => {
      if (r && typeof r === 'object') {
        const variable = ctx.vars[r.v], cur = ic.boundVariables && ic.boundVariables[f[i]];
        if (variable && !(cur && cur.id === variable.id)) { ic.setBoundVariable(f[i], variable); st.overrides++; }
      } else if (typeof r === 'number' && ic[f[i]] !== r && !(ic.boundVariables && ic.boundVariables[f[i]])) { ic[f[i]] = r; st.overrides++; }
    });
  }
}
// Walk the resolved tree and the instance's own children together; set what differs.
async function nested(t, node, owners, ctx, st, path) {
  const exp = [], seen = new Set();
  for (const c of t.c || []) {
    const sl = c.slot || [];
    if (sl.some((s) => s.of === owners[owners.length - 1])) { const f = sl.find((s) => s.of === owners[owners.length - 1]).f; if (!seen.has(f)) { seen.add(f); exp.push(null); } }
    else if (sl.some((s) => owners.includes(s.of))) continue;
    else exp.push(c);
  }
  const kids = node.children;
  if (exp.length !== kids.length) st.nestedMismatch.push(`${path}: tree has ${exp.length} nodes, instance has ${kids.length}`);
  for (let i = 0; i < Math.min(exp.length, kids.length); i++) if (exp[i]) await nestedPair(exp[i], kids[i], owners, ctx, st, path + '/' + (exp[i].w || exp[i].t));
  for (let i = exp.length; i < kids.length; i++) kids[i].visible = false;
}
async function nestedPair(tc, ic, owners, ctx, st, path) {
  const bad = (why) => st.nestedMismatch.push(path + ': ' + why);
  overrides(tc, ic, st, ctx);
  if (tc.t === 'text') {
    if (ic.type !== 'TEXT') return bad('text vs ' + ic.type);
    if (!(ic.componentPropertyReferences && ic.componentPropertyReferences.characters) && ic.characters !== tc.text.s) ic.characters = tc.text.s;
  } else if (tc.t === 'icon') {
    const cp = tc.icon.cp;
    if (ic.type === 'INSTANCE') {
      const comp = (await sigIndex(ctx)).get('icon-' + cp);
      if (!comp) { st.missingIcons.push(cp); bad('no icon component ' + cp); } else if ((await ic.getMainComponentAsync()) !== comp) ic.swapComponent(comp);
    } else bad('icon vs ' + ic.type);
  } else if (tc.comp) {
    if (ic.type !== 'INSTANCE') return bad('component vs ' + ic.type);
    if (tc.sig && sigOf(await ic.getMainComponentAsync()) !== tc.sig) {
      const comp = (await sigIndex(ctx)).get(tc.sig);
      if (comp) ic.swapComponent(comp); else return bad('no component for sig ' + tc.sig);
    }
    setTexts(tc, ic, st, path);
    await nested(tc, ic, owners.concat(tc.comp), ctx, st, path);
  } else if (ic.type === 'TEXT') bad('frame vs TEXT');
  else await nested(tc, ic, owners, ctx, st, path);
}

function setTexts(t, inst, st, path) {
  const keys = textKeys(inst.componentProperties), tx = collectTexts(t, []), names = propNames(tx.map((x) => x.prop)), props = {};
  tx.forEach((x, i) => { if (keys[names[i]]) props[keys[names[i]]] = x.text.s; else st.nestedMismatch.push(`${path}: no text property "${names[i]}"`); });
  if (Object.keys(props).length) inst.setProperties(props);
}

async function buildInstance(t, comp, parent, ctx, st, opts) {
  const inst = comp.createInstance();
  parent.appendChild(inst);
  inst.name = t.comp || t.w;
  if (t.src) inst.annotations = [{ label: 'src: ' + t.src }];
  st.instances++;
  const main = opts && opts.main;
  if (main) inst.isExposedInstance = true; // its properties show in the parent's sidebar
  overrides(t, inst, st, ctx);
  setTexts(t, inst, st, t.comp);
  await nested(t, inst, [t.comp], ctx, st, t.comp);
  const groups = slotNodes(t, t.comp, {});
  for (const f of Object.keys(groups)) {
    let nodes = groups[f];
    if (main) { // a wrapper's own sample content is never baked into its main: it is filled on each placed instance
      nodes.forEach((n) => { const e = (n.slot || []).find((x) => x.of === main); if (e) opts.passed.add(e.f); });
      nodes = nodes.filter((n) => !(n.slot || []).some((x) => x.of === main));
    }
    if (!nodes.length) continue;
    let slot = inst.findOne((n) => n.type === 'SLOT' && n.name === f);
    if (!slot) { // a wrapper has no slot of its own (Figma refuses a slot inside a nested slot): use its inner instance's
      const chain = nodes[0].slot || [], at = chain.findIndex((x) => x.of === t.comp);
      for (const e of chain.slice(at + 1)) {
        const nest = inst.findOne((n) => n.type === 'INSTANCE' && n.name === e.of);
        slot = nest && nest.findOne((n) => n.type === 'SLOT' && n.name === e.f);
        if (slot) break;
      }
    }
    if (!slot) { st.missingSlots.push(t.comp + '.' + f); continue; }
    for (const c of nodes) await build(c, slot, ctx, st, null, t);
  }
  return inst;
}

async function build(t, parent, ctx, st, opts, pt) {
  st.nodes++;
  if (opts && opts.main) {
    const s = slotOf(t, opts.main);
    if (s) {
      if (!opts.slots.has(s.f)) { opts.slots.add(s.f); const sl = takeSlot(opts, s.f); parent.appendChild(sl); shapeSlot(sl, parent); }
      return null;
    }
  }
  let n;
  if (t.comp && t.sig) {
    const comp = (await sigIndex(ctx)).get(t.sig);
    if (comp) n = await buildInstance(t, comp, parent, ctx, st, opts);
  }
  if (!n && t.t === 'text') n = await buildText(t, parent, ctx, st, opts, pt);
  else if (!n && t.t === 'icon') n = await buildIcon(t, parent, ctx, st);
  else if (!n && t.t === 'image') {
    n = figma.createRectangle(); parent.appendChild(n); size(n, t); n.name = 'image';
    const hash = ctx.images && ctx.images[t.image];
    if (hash && figma.getImageByHash(hash)) n.fills = [{ type: 'IMAGE', imageHash: hash, scaleMode: 'FILL' }];
    else { n.fills = [paintFor({ hex: '#CCCCCCFF' }, ctx).paint]; st.rawPaints++; st.missingImages++; }
  } else if (!n) {
    n = figma.createFrame(); parent.appendChild(n);
    applyStyle(n, t, ctx, st); size(n, t);
    n.name = t.w || 'Frame';
    if (t.comp) { n.name += ' (unlinked)'; st.unlinked++; }
    for (const c of t.c || []) await build(c, n, ctx, st, opts, t);
  }
  fit(n, t, parent, pt);
  return n;
}
const newStats = () => ({ nodes: 0, instances: 0, unlinked: 0, boundPaints: 0, rawPaints: 0, missingSlots: [], nestedMismatch: [], approxJustify: 0, overrides: 0, missingIcons: [], missingImages: 0, fontFailed: [] });
const clear = (n) => { for (const c of [...n.children]) c.remove(); };
// A rebuilt component keeps its slot nodes: each createSlot adds a SLOT property, and re-runs would pile them up.
// A bare slot stacks nothing: its content would pile up at 0,0. It lays out like the parent it sits in.
function shapeSlot(sl, parent) {
  sl.layoutMode = parent.layoutMode === 'HORIZONTAL' ? 'HORIZONTAL' : 'VERTICAL';
  try { sl.layoutSizingHorizontal = 'FILL'; sl.layoutSizingVertical = 'HUG'; } catch (e) { /* parent has no auto layout */ }
}
function takeSlot(opts, f) {
  const sl = opts.keep.get(f) || opts.comp.createSlot();
  opts.keep.delete(f); sl.name = f;
  return sl;
}

async function upsertComponent(def) {
  const ctx = await getCtx(), page = pageByPrefix('02');
  await figma.setCurrentPageAsync(page);
  const sigs = await sigIndex(ctx);
  const name = def.section + '/' + def.cls, st = newStats();
  let owner = page.findOne((n) => (n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') && n.name === name);
  const single = def.variants.length === 1, fresh = [], used = new Set();
  const pool = owner ? (owner.type === 'COMPONENT_SET' ? owner.children : [owner]) : [];
  // match existing variants by sig first, then (in a set) by name; a lone component serves the first variant if none match
  const comps = def.variants.map((v) => {
    const c = pool.find((x) => !used.has(x) && sigOf(x) === v.sig) || (owner && owner.type === 'COMPONENT_SET' ? pool.find((x) => !used.has(x) && x.name === v.name) : null);
    if (c) used.add(c);
    return c || null;
  });
  if (owner && comps[0] === null && !used.has(pool[0]) && (owner.type === 'COMPONENT' || single)) { comps[0] = pool[0]; used.add(pool[0]); }
  for (let i = 0; i < comps.length; i++) if (!comps[i]) { comps[i] = figma.createComponent(); fresh.push(comps[i]); }
  const texts = [];
  for (let i = 0; i < comps.length; i++) {
    const c = comps[i], v = def.variants[i];
    const keep = new Map(c.findAll((n) => n.type === 'SLOT').map((x) => [x.name, x]));
    keep.forEach((x) => c.appendChild(x));
    for (const x of [...c.children]) if (!keep.has(x.name) || x.type !== 'SLOT') x.remove();
    c.name = single && (!owner || owner.type === 'COMPONENT') ? name : v.name;
    applyStyle(c, v.tree, ctx, st); size(c, v.tree);
    const opts = { main: def.cls, comp: c, slots: new Set(), passed: new Set(), texts: [], keep };
    for (const ch of v.tree.c || []) await build(ch, c, ctx, st, opts, v.tree);
    // a wrapper (one nested instance, same size) must resize with its child
    const only = c.children.filter((k) => k.type !== 'SLOT');
    if (only.length === 1 && only[0].type === 'INSTANCE') {
      const k = only[0];
      if (c.layoutMode && c.layoutMode !== 'NONE') { k.layoutSizingHorizontal = 'FILL'; k.layoutSizingVertical = 'FILL'; }
      else { k.x = 0; k.y = 0; k.constraints = { horizontal: 'STRETCH', vertical: 'STRETCH' }; }
    }
    for (const f of def.slots || []) if (!opts.slots.has(f) && !opts.passed.has(f)) { opts.slots.add(f); const sl = takeSlot(opts, f); c.appendChild(sl); shapeSlot(sl, c); }
    keep.forEach((x) => x.remove());
    c.description = [def.doc, 'sig:' + v.sig].filter(Boolean).join('\n');
    sigs.set(v.sig, c);
    texts.push(opts.texts);
  }
  if (!owner) owner = single ? comps[0] : figma.combineAsVariants(comps, page);
  else if (owner.type === 'COMPONENT_SET') fresh.forEach((c) => owner.appendChild(c));
  else if (!single) owner = figma.combineAsVariants(comps, page);
  owner.name = name;
  let sec = page.children.find((n) => n.type === 'SECTION' && n.name === def.section);
  if (!sec) { sec = figma.createSection(); sec.name = def.section; }
  if (owner.parent !== sec) sec.appendChild(owner);
  // TEXT properties live on the set (or the lone component), by name; a name shared by several variants is one property.
  const existing = textKeys(owner.componentPropertyDefinitions);
  const named = texts.map((list) => propNames(list.map((x) => x.prop)));
  named.forEach((names, v) => names.forEach((nm, i) => {
    if (!existing[nm]) existing[nm] = owner.addComponentProperty(nm, 'TEXT', texts[v][i].n.characters);
  }));
  texts.forEach((list, v) => list.forEach((x, i) => { x.n.componentPropertyReferences = { characters: existing[named[v][i]] }; }));
  return { id: owner.id, variantIds: comps.map((c) => c.id), stats: st };
}

async function placeScreen(a, sectionName, pagePrefix = '03') {
  const ctx = await getCtx(), page = pageByPrefix(pagePrefix);
  await figma.setCurrentPageAsync(page);
  await sigIndex(ctx);
  await figma.setCurrentPageAsync(page);
  let sec = page.children.find((n) => n.type === 'SECTION' && n.name === sectionName);
  if (!sec) { sec = figma.createSection(); sec.name = sectionName; page.appendChild(sec); }
  const id = `id: ${a.screen} · state: ${a.state} · device: ${a.device}`;
  const cands = [...page.children, ...page.children.filter((n) => n.type === 'SECTION').flatMap((s) => s.children)];
  let fr = cands.find((n) => n.type === 'FRAME' && (n.annotations || []).some((x) => x.label === id));
  const st = newStats();
  if (fr) clear(fr);
  else {
    fr = figma.createFrame(); sec.appendChild(fr);
    fr.x = sec.children.filter((c) => c !== fr).reduce((m, c) => Math.max(m, c.x + c.width + 80), 0);
    fr.y = 0;
  }
  fr.name = a.title || `${a.screen} / ${a.state} / ${a.device}`;
  fr.annotations = [{ label: id }].concat(a.src ? [{ label: 'src: ' + a.src }] : []);
  applyStyle(fr, a.tree, ctx, st); size(fr, a.tree);
  for (const c of a.tree.c || []) await build(c, fr, ctx, st, null, a.tree);
  st.frameId = fr.id;
  return st;
}

async function lint(sectionName) {
  const r = { defaultNames: 0, unboundPaints: 0, detached: 0, missingIds: 0, duplicateIds: 0, examples: [] };
  const seen = new Set();
  const visit = async (n) => {
    if (n.type !== 'TEXT' && isDefaultName(n.name)) { r.defaultNames++; r.examples.push(n.name); }
    for (const f of (Array.isArray(n.fills) ? n.fills : []).concat(Array.isArray(n.strokes) ? n.strokes : [])) {
      if (f.visible !== false && (f.type === 'GRADIENT_LINEAR' || (f.type === 'SOLID' && !(f.boundVariables && f.boundVariables.color)))) r.unboundPaints++;
    }
    if (n.type === 'INSTANCE') {
      if (!(await n.getMainComponentAsync())) r.detached++;
      for (const s of n.findAll((x) => x.type === 'SLOT')) for (const c of s.children) await visit(c);
      return;
    }
    for (const c of n.children || []) await visit(c);
  };
  const prev = figma.currentPage;
  for (const p of ['02', '03']) {
    const page = pageByPrefix(p);
    await figma.setCurrentPageAsync(page);
    const sec = page.children.find((n) => n.type === 'SECTION' && n.name === sectionName);
    if (!sec) continue;
    for (const c of sec.children) {
      await visit(c);
      if (p === '03' && c.type === 'FRAME') {
        const l = (c.annotations || []).map((x) => x.label).find((x) => x.startsWith('id: '));
        if (!l) r.missingIds++; else if (seen.has(l)) r.duplicateIds++; else seen.add(l);
      }
    }
  }
  await figma.setCurrentPageAsync(prev);
  r.examples = r.examples.slice(0, 10);
  return r;
}

async function propagationSelfTest(ids) {
  let checked = 0, failed = 0;
  for (const id of ids) {
    const node = await figma.getNodeByIdAsync(id);
    if (!node) { failed++; continue; }
    const mains = node.type === 'COMPONENT_SET' ? node.children : [node];
    const main = mains.find((m) => m.layoutMode && m.layoutMode !== 'NONE') || mains[0];
    const field = main.layoutMode && main.layoutMode !== 'NONE' ? 'paddingLeft' : 'cornerRadius';
    const before = main[field];
    main[field] = before + 1;
    for (const inst of await main.getInstancesAsync()) { checked++; if (inst[field] !== before + 1) failed++; }
    main[field] = before;
  }
  return { checked, failed };
}

async function run(d) {
  await context();
  CTX.images = d.data.images || {};
  const out = [];
  if (d.kind === 'kit') for (const c of d.data.components) out.push(await upsertComponent(c));
  else if (d.kind === 'screens') for (const s of d.data.screens) out.push(await placeScreen(s, d.data.section, d.data.page));
  else if (d.kind === 'call') out.push(await PB[d.data.fn](...d.data.args));
  else throw new Error('unknown kind ' + d.kind);
  return out;
}

const PB = { setImages: async (m) => { (await getCtx()).images = m; }, context, upsertComponent, placeScreen, lint, propagationSelfTest, run, pure: { layoutProps, paintFor, isDefaultName } };
return data && data.kind ? PB.run(data) : PB;

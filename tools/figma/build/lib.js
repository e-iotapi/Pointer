// Runs inside use_figma as the body of `new Function('figma','data', lib)`.
// With no data it returns PB; with {kind,data} it runs that batch.
const FONT_STYLE = { 400: 'Regular', 500: 'Medium', 600: 'SemiBold', 700: 'Bold', 800: 'ExtraBold' };
const FAMILY = { MontserratFull: 'Montserrat' };
// Figma has no around/evenly: they fall back to SPACE_BETWEEN and are counted (approxJustify).
const MAIN = { start: 'MIN', center: 'CENTER', end: 'MAX', between: 'SPACE_BETWEEN', spaceBetween: 'SPACE_BETWEEN', spaceAround: 'SPACE_BETWEEN', spaceEvenly: 'SPACE_BETWEEN' };
const CROSS = { start: 'MIN', center: 'CENTER', end: 'MAX', stretch: 'MIN', baseline: 'BASELINE' };
const ALIGN = { left: 'LEFT', start: 'LEFT', center: 'CENTER', right: 'RIGHT', end: 'RIGHT', justify: 'JUSTIFIED' };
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
    paddingTop: Math.max(0, num(p[0])), paddingRight: Math.max(0, num(p[1])), paddingBottom: Math.max(0, num(p[2])), paddingLeft: Math.max(0, num(p[3])), // a negative offset (child outside the box) is no padding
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
// Position 0 sits at `begin`, 1 at `end` (x,y from -1 to 1, y down); the transform maps node (u,v) in 0..1 to the gradient's own axes.
function gradientPaint(g) {
  const [bx, by] = g.begin || [-1, 0], [ex, ey] = g.end || [1, 0];
  const bu = (bx + 1) / 2, bv = (by + 1) / 2, du = (ex - bx) / 2, dv = (ey - by) / 2, d2 = du * du + dv * dv || 1;
  const a = du / d2, b = dv / d2;
  return {
    type: 'GRADIENT_LINEAR',
    gradientStops: g.stops.map(([position, hex]) => ({ position, color: hexRGBA(hex) })),
    gradientTransform: [[a, b, -(a * bu + b * bv)], [-b, a, 0.5 + (b * bu - a * bv)]],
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
      if (m) ctx.sigs.set(keyOf(c, m[1]), c);
    }
  }
  await figma.setCurrentPageAsync(prev);
  return ctx.sigs;
}

function bindNum(node, field, v, ctx, st) {
  if (v && typeof v === 'object' && v.v) { if (ctx.vars[v.v]) { node.setBoundVariable(field, ctx.vars[v.v]); st.boundPaints++; } }
}
// The exporter gives a padded Container a `layout` with no `dir`: its one child is placed by x,y. One child: a row,
// centred both ways (a Center inside a Container: the gallery shows it so even where the exported x is 0). Several (a Stack): free placement, no auto layout.
// A frame with several children and no layout (a ListView): when they are one aligned column that never overlaps, it is a column.
// A larger gap than the smallest goes into the child's top padding (a child that cannot take padding: the frame stays free).
function inferColumn(t) {
  const k = t.c || [];
  if (t.t !== 'frame' || k.length < 2 || (t.layout && t.layout.dir) || (t.layout && t.layout.pad)) return;
  if (k.some((c) => ![c.x, c.y, c.w_, c.h].every(Number.isFinite))) return;
  const s = [...k].sort((a, b) => a.y - b.y), x = s[0].x, w = s[0].w_;
  if (s.some((c) => Math.abs(c.x - x) > 0.6 || Math.abs(c.w_ - w) > 0.6)) return;
  const gaps = s.slice(1).map((c, i) => c.y - (s[i].y + s[i].h));
  if (gaps.some((g) => g < -0.6)) return;
  const base = Math.max(0, Math.min(...gaps)), extra = gaps.map((g) => Math.max(0, g - base));
  // a gap larger than the smallest goes into the padding of an unpainted neighbour (the one before, else the one after); two painted ones get a spacer
  const bare = (c) => c.t === 'frame' && !c.fill && !c.gradient && !c.stroke && !c.shadow && !(c.radius || []).some((r) => r);
  const out = [s[0]];
  extra.forEach((e, i) => {
    const prev = s[i], next = s[i + 1];
    if (e > 0.6 && bare(prev)) { const p = (prev.layout && prev.layout.pad) || [0, 0, 0, 0]; prev.layout = { ...(prev.layout || {}), pad: [p[0], p[1], num(p[2]) + e, p[3]] }; prev.h += e; }
    else if (e > 0.6 && bare(next)) { const p = (next.layout && next.layout.pad) || [0, 0, 0, 0]; next.layout = { ...(next.layout || {}), pad: [num(p[0]) + e, p[1], p[2], p[3]] }; next.h += e; }
    else if (e > 0.6) out.push({ t: 'frame', w: '· gap', x, y: prev.y + prev.h, w_: w, h: e, c: [] });
    out.push(next);
  });
  t.c = out;
  const used = s[0].y + t.c.reduce((m, c) => m + c.h, 0) + base * (t.c.length - 1);
  t.layout = { dir: 'col', gap: base, pad: [s[0].y, Math.max(0, t.w_ - x - w), Math.max(0, t.h - used), x], cross: 'stretch', inferred: true };
}
// The same for a row the emitter could not describe (gaps differ by more than it allows): children in one line, centred or top-aligned.
// A gap larger than the smallest is a spacer frame; the Expanded mark stays, the parent was a real Row.
function inferRow(t) {
  const k = t.c || [];
  if (t.t !== 'frame' || k.length < 2 || (t.layout && t.layout.dir) || k.some((c) => ![c.x, c.y, c.w_, c.h].every(Number.isFinite))) return;
  const s = [...k].sort((a, b) => a.x - b.x), gaps = s.slice(1).map((c, i) => c.x - (s[i].x + s[i].w_));
  if (gaps.some((g) => g < -0.6)) return;
  const mid = (c) => c.y + c.h / 2, centred = s.every((c) => Math.abs(mid(c) - mid(s[0])) < 0.6), top = s.every((c) => Math.abs(c.y - s[0].y) < 0.6);
  if (!centred && !top) return;
  const base = Math.max(0, Math.min(...gaps)), end = s[s.length - 1].x + s[s.length - 1].w_;
  const out = [s[0]];
  gaps.forEach((g, i) => { if (g - base > 0.6) out.push({ t: 'frame', w: '· gap', x: s[i].x + s[i].w_, y: s[i].y, w_: g - base, h: 1, c: [] }); out.push(s[i + 1]); });
  t.c = out;
  t.layout = { ...(t.layout || {}), dir: 'row', gap: base, cross: centred ? 'center' : 'start' };
  if (!t.layout.pad) t.layout.pad = [centred ? 0 : s[0].y, Math.max(0, t.w_ - end), 0, s[0].x];
  const pd = t.layout.pad, tall = Math.max(...out.map((c) => c.h)) + num(pd[0]) + num(pd[2]);
  if (centred && t.h - tall > 0.6) t.layout.minH = t.h;
}
function fixLayout(t) {
  inferColumn(t);
  inferRow(t);
  const l = t.layout;
  if (!l || l.dir) return;
  const k = t.c || [];
  if (k.length !== 1) { delete t.layout; return; }
  // a child as wide as the box, or a slot, fills it (a card around its content); a narrow child sits in the middle
  const kid = k[0], fills = (kid.slot && kid.slot.length) || kid.w_ >= t.w_ * 0.85;
  t.layout = fills ? { ...l, dir: 'col', main: 'start', cross: 'stretch', gap: 0 } : { ...l, dir: 'row', main: 'center', cross: 'center', gap: 0 };
}
function applyStyle(n, t, ctx, st) {
  fixLayout(t);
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
    if (t.layout && t.layout.minH) { try { n.minHeight = t.layout.minH; } catch (e) { refuse(st, 'minHeight', t, e); } } // a row taller than its content keeps its height as a minimum
    bindNum(n, 'itemSpacing', t.layout.gap, ctx, st);
    ['paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft'].forEach((f, i) => bindNum(n, f, (t.layout.pad || [])[i], ctx, st));
  } else n.layoutMode = 'NONE';
}
const size = (n, t) => { if (t.w_ > 0 && t.h > 0) n.resize(t.w_, t.h); };

// What Figma refused is never silent: it goes to st.refused with the widget it was for.
const refuse = (st, what, t, e) => st.refused.push(what + ' on ' + (t.w || t.t) + (t.src ? ' (' + t.src + ')' : '') + (e && e.message ? ': ' + String(e.message).slice(0, 80) : ''));

// `hug` (w, h, wh): the app let the box choose that size; `maxW`: it fills its parent up to that width and is centred.
// `ex` = the axes an explicit FILL already took (Expanded, stretch, maxW): hug leaves those alone.
function hugIt(n, t, st, ex = {}) {
  const h = t.hug || '';
  try {
    if (/w/.test(h) && !ex.w) n.layoutSizingHorizontal = 'HUG';
    if (/h/.test(h) && !ex.h) n.layoutSizingVertical = 'HUG';
  } catch (e) { refuse(st, 'HUG', t, e); }
  if (t.maxW) {
    try { n.layoutSizingHorizontal = 'FILL'; } catch (e) { refuse(st, 'FILL for maxW', t, e); }
    try { n.maxWidth = t.maxW; } catch (e) { refuse(st, 'maxWidth', t, e); }
  }
}

// Place a built node in its parent: absolute position, or FILL. An explicit FILL (Expanded, stretch, maxW) wins over hug;
// hug wins over the guessed fills (a slot's width, "as wide as its parent").
function fit(n, t, parent, pt, st) {
  const ex = fit0(n, t, parent, pt, st);
  hugIt(n, t, st, ex);
}
function fit0(n, t, parent, pt, st) {
  const ex = { w: !!t.maxW, h: false }, hug = t.hug || '';
  const pl = parent.layoutMode;
  if (!pl || pl === 'NONE') { if (t.x != null) { n.x = t.x; n.y = t.y; } return ex; }
  const fill = (axis, explicit) => {
    if (!explicit && hug.includes(axis)) return;
    try { axis === 'w' ? (n.layoutSizingHorizontal = 'FILL') : (n.layoutSizingVertical = 'FILL'); if (explicit) ex[axis] = true; } catch (e) { refuse(st, 'FILL', t, e); }
  };
  // rows placed in a vertical slot fill its width
  if (parent.type === 'SLOT' && pl === 'VERTICAL') fill('w', false);
  // an Expanded or Flexible-tight child fills its parent's main axis
  if (t.flex && t.fit !== 'loose' && pt && pt.layout && !pt.layout.inferred) fill(pt.layout.dir === 'row' ? 'w' : 'h', true);
  if (t.wrap) fill('w', true);
  if (!pt || !pt.layout || n.type === 'SLOT') return ex;
  const row = pt.layout.dir === 'row', pad = pt.layout.pad || [0, 0, 0, 0];
  const inner = (row ? pt.h - num(pad[0]) - num(pad[2]) : pt.w_ - num(pad[1]) - num(pad[3]));
  const mine = row ? t.h : t.w_;
  if (pt.layout.cross === 'stretch') fill(row ? 'h' : 'w', true);
  else if (mine > 0 && inner > 0 && mine >= inner - 0.5) fill(row ? 'h' : 'w', false);
  return ex;
}

const slotOf = (t, cls) => (t.slot || []).find((s) => s.of === cls);
// A slot's name is decided here only: one slot is `Content`, several are the field name in words (`titleBadge` -> `Title badge`).
// The code name stays in the component's description: `slots:Content=child` (more: `slots:A=a,B=b`).
const slotLabel = (fields, f) => (fields.length === 1 ? 'Content' : f.replace(/([A-Z])/g, ' $1').toLowerCase().replace(/^./, (c) => c.toUpperCase()));
const slotsLine = (fields) => (fields.length ? 'slots:' + fields.map((f) => slotLabel(fields, f) + '=' + f).join(',') : '');
const labelsOf = (comp) => { const m = /(?:^|\n)slots:(.*)/.exec((comp && comp.description) || ''); return Object.fromEntries((m ? m[1].split(',') : []).map((p) => p.split('=').reverse())); };
// true when an INSTANCE lies between n and root: its slots belong to the instance and cannot be moved or filled from here
const viaInstance = (n, root) => { for (let p = n.parent; p && p.id !== root.id; p = p.parent) if (p.type === 'INSTANCE') return true; return false; };
const ownSlots = (root) => root.findAll((n) => n.type === 'SLOT' && !viaInstance(n, root));
const ownSlot = (inst, name) => ownSlots(inst).find((n) => n.name === name) || null;
async function slotIn(inst, f) { const m = await inst.getMainComponentAsync(); return ownSlot(inst, labelsOf(m)[f] || f); }
// Rows marked for `cls`, by field. `carrier` is the topmost node (below t) that carries a mark of a component nested in t,
// so rows behind an in-between layer (RowGroup > AppCard > Column > rows) travel with their Column.
// (marks of the owners above t are not nested components: they are left out)
const marksAfter = (n, cls, outer) => (n.slot || []).filter((x) => x.of !== cls && !(outer && outer.has(x.of)));
function slotTargets(t, cls, out, carrier, outer = new Set((t.slot || []).map((x) => x.of))) {
  for (const c of t.c || []) {
    const own = slotOf(c, cls), car = carrier || (marksAfter(c, cls, outer).length ? c : null);
    if (own) (out[own.f] = out[own.f] || []).push({ node: c, carrier: car }); else slotTargets(c, cls, out, car, outer);
  }
  return out;
}
const isDivider = (n) => n.comp === 'CardDivider' || n.w === 'CardDivider';
const hasContent = (n) => n.t === 'text' || n.t === 'icon' || n.t === 'image' || (n.comp && !isDivider(n)) || (n.c || []).some(hasContent);
// A main component never keeps the sample rows (nor the dividers between them). Nothing but layout left: null.
function stripMain(n, main, passed) {
  const s = slotOf(n, main);
  if (s) { passed.add(s.f); return null; }
  if (!n.c) return n;
  const r = n.c.map((k) => stripMain(k, main, passed));
  if (r.every((k, i) => k === n.c[i])) return n;
  let c = r.filter(Boolean);
  if (r.some((k) => !k)) c = c.filter((k) => !isDivider(k));
  const out = { ...n, c };
  return hasContent(out) ? out : null;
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
  if (tx.align) n.textAlignHorizontal = ALIGN[tx.align] || 'LEFT';
  if (tx.color) { const r = paintFor(tx.color, ctx); n.fills = [r.paint]; r.bound ? st.boundPaints++ : st.rawPaints++; }
  if (t.w_ > 0) {
    const lineH = (tx.size || 14) * (tx.lh && tx.lh < 5 ? tx.lh : 1.3);
    const col = pt && pt.layout && pt.layout.dir !== 'row', pad = (pt && pt.layout && pt.layout.pad) || [0, 0, 0, 0];
    const fills = col && (pt.layout.cross === 'stretch' || t.w_ >= pt.w_ - num(pad[1]) - num(pad[3]) - 0.5);
    // a one-line label that does not fill its parent hugs its content, so a longer override is not cut off
    const left = !tx.align || tx.align === 'left' || tx.align === 'start', oneLine = t.h <= lineH * 1.5 && !/\n/.test(tx.s);
    // a one-line left-aligned text in a column takes the column's width, so a longer text wraps instead of running out of the box
    if (oneLine && col && left && pt.layout.cross !== 'center' && pt.layout.cross !== 'end') { n.textAutoResize = 'HEIGHT'; n.resize(t.w_, n.height || t.h || 1); t.wrap = true; }
    else if (oneLine && (!fills || left)) n.textAutoResize = 'WIDTH_AND_HEIGHT';
    else { n.textAutoResize = 'HEIGHT'; n.resize(t.w_, n.height || t.h || 1); }
  }
  if (t.src) n.annotations = [{ label: 'src: ' + t.src }];
  n.name = tx.s.length > 40 ? tx.s.slice(0, 40) : tx.s;
  if (opts && opts.texts) opts.texts.push({ n, prop: t.prop });
  return n;
}

// An icon's colour is set on its vector layers (an override on the instance).
function iconColour(n, c, ctx, st) {
  if (!c || (c.v && !ctx.vars[c.v])) return;
  const r = paintFor(c, ctx);
  for (const v of n.findAll((x) => x.type === 'VECTOR' || x.type === 'BOOLEAN_OPERATION' || x.type === 'ELLIPSE' || x.type === 'RECTANGLE' || x.type === 'STAR' || x.type === 'POLYGON')) { v.fills = [r.paint]; r.bound ? st.boundPaints++ : st.rawPaints++; }
}
async function buildIcon(t, parent, ctx, st) {
  const cp = t.icon.cp, comp = (await sigIndex(ctx)).get('icon-' + cp);
  let n;
  if (comp) {
    n = comp.createInstance(); st.instances++; parent.appendChild(n); n.name = 'icon ' + cp;
    if (t.w_ > 0 && Math.abs(n.width - t.w_) > 0.5) n.resize(t.w_, t.h || t.w_);
    iconColour(n, t.icon.color, ctx, st);
  }
  else { // never a guessed glyph: Flutter's codepoints are not Figma's
    st.missingIcons.push(cp);
    n = figma.createFrame(); parent.appendChild(n); size(n, t); n.fills = []; n.name = 'icon ' + cp + ' (missing)';
  }
  if (t.src) n.annotations = [{ label: 'src: ' + t.src }];
  return n;
}

// Two classes can share a structure hash, so a component is found by class and sig together (icons by their own sig).
const clsOf = (c) => (c.parent && c.parent.type === 'COMPONENT_SET' ? c.parent : c).name.split('/').pop();
const keyOf = (c, sig) => (/^icon-/.test(sig) ? sig : clsOf(c) + ':' + sig);
const sigOf = (c) => { const m = c && /(?:^|\n)sig:(\S+)/.exec(c.description || ''); return m && m[1]; };
// Figma does not keep insertion order in property maps and appends '#id' to keys, so look TEXT keys up by name.
const textKeys = (o) => Object.fromEntries(Object.keys(o).filter((k) => o[k].type === 'TEXT').map((k) => [k.split('#')[0], k]));
// A text's property name is its `prop`, else text, text 2, text 3 in order.
function propNames(props) { let n = 0; return props.map((p) => p || (++n === 1 ? 'text' : 'text ' + n)); }
const same = (a, b) => Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b) < 0.01 && Math.abs((a.opacity ?? 1) - (b.opacity ?? 1)) < 0.01;
// Fill, stroke colour and radius differ per placement: set them on the instance. A bound colour stays bound
// (a different {v} becomes a bound override); a bound colour in the main is never replaced by a raw one.
function overrides(tc, ic, st, ctx) {
  fixLayout(tc);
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
      } else if (typeof v === 'number' && ic[field] !== Math.max(0, v)) { ic[field] = Math.max(0, v); st.overrides++; }
    });
  }
  if (tc.radius && 'topLeftRadius' in ic) {
    const f = ['topLeftRadius', 'topRightRadius', 'bottomRightRadius', 'bottomLeftRadius'];
    tc.radius.forEach((r, i) => {
      if (r && typeof r === 'object') {
        const variable = ctx.vars[r.v], cur = ic.boundVariables && ic.boundVariables[f[i]];
        if (variable && !(cur && cur.id === variable.id)) { ic.setBoundVariable(f[i], variable); st.overrides++; }
      } else if (typeof r === 'number' && ic[f[i]] !== r) {
        if (ic.boundVariables && ic.boundVariables[f[i]]) ic.setBoundVariable(f[i], null); // a raw radius beats a bound one
        ic[f[i]] = r; st.overrides++;
      }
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
  // an instance shows every slot of its component, used or not: pair the tree's nodes with the plain children only
  const kids = node.children.filter((k) => k.type !== 'SLOT'), want = exp.filter(Boolean);
  // a leaf in the tree (a painted mark, a bar) keeps whatever its main draws: not a mismatch
  if (want.length && want.length !== kids.length) st.nestedMismatch.push(`${path}: tree has ${want.length} nodes, instance has ${kids.length}`);
  for (let i = 0; i < Math.min(want.length, kids.length); i++) await nestedPair(want[i], kids[i], owners, ctx, st, path + '/' + (want[i].w || want[i].t));
  for (let i = want.length; i < kids.length; i++) kids[i].visible = false;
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
      if (comp) iconColour(ic, tc.icon.color, ctx, st);
    } else bad('icon vs ' + ic.type);
  } else if (tc.comp) {
    if (ic.type !== 'INSTANCE') return bad('component vs ' + ic.type);
    const main = tc.sig && (await ic.getMainComponentAsync());
    if (tc.sig && !(main && keyOf(main, sigOf(main) || '') === tc.comp + ':' + tc.sig)) {
      const comp = (await sigIndex(ctx)).get(tc.comp + ':' + tc.sig);
      if (comp) ic.swapComponent(comp); else return bad('no component for sig ' + tc.sig);
    }
    setTexts(tc, ic, st, path);
    await nested(tc, ic, owners.concat(tc.comp), ctx, st, path);
    // content the outer widget passed into this inner component's slot (a row inside its own card): it is this placement's, not the main's sample
    const groups = slotTargets(tc, tc.comp, {});
    for (const f of Object.keys(groups)) {
      const slot = await slotIn(ic, f);
      if (!slot) { st.missingSlots.push(path + '.' + f); continue; }
      for (const k of [...slot.children]) k.remove();
      const done = new Set();
      for (const it of groups[f]) { const whole = it.carrier || it.node; if (done.has(whole)) continue; done.add(whole); await build(whole, slot, ctx, st, null, tc); }
    }
  } else if (tc.t === 'image') { if (ic.type !== 'RECTANGLE') bad('image vs ' + ic.type); } // its picture is in the main
  else if (!ic.children) bad('frame vs ' + ic.type);
  else await nested(tc, ic, owners, ctx, st, path);
}

function setTexts(t, inst, st, path) {
  const keys = textKeys(inst.componentProperties), tx = collectTexts(t, []), names = propNames(tx.map((x) => x.prop)), props = {};
  // a text that is not a property keeps its own layer: set the text on it (same order as the tree)
  const layers = inst.findAll((n) => { if (n.type !== 'TEXT') return false; for (let p = n.parent; p && p.id !== inst.id; p = p.parent) if (p.type === 'INSTANCE') return false; return true; });
  tx.forEach((x, i) => {
    if (keys[names[i]]) props[keys[names[i]]] = x.text.s;
    else if (layers.length === tx.length) layers[i].characters = x.text.s;
    else st.nestedMismatch.push(`${path}: no text property "${names[i]}"`);
  });
  if (Object.keys(props).length) inst.setProperties(props);
}

async function buildInstance(t, comp, parent, ctx, st, opts) {
  const inst = comp.createInstance();
  parent.appendChild(inst);
  inst.name = t.comp || t.w;
  if (t.src) inst.annotations = [{ label: 'src: ' + t.src }];
  st.instances++;
  const main = opts && opts.main;
  if (main && Object.keys(inst.componentProperties || {}).length) { try { inst.isExposedInstance = true; } catch (e) { refuse(st, 'isExposedInstance', t, e); } } // its properties show in the parent's sidebar
  // an instance starts at its main's size: give it the size the tree has, and let it grow with what goes into a slot
  if (t.w_ > 0 && t.h > 0 && (Math.abs(inst.width - t.w_) > 0.5 || Math.abs(inst.height - t.h) > 0.5)) inst.resize(t.w_, t.h);
  if (inst.findOne((n) => n.type === 'SLOT')) { try { inst.layoutSizingVertical = 'HUG'; } catch (e) { refuse(st, 'HUG (instance with a slot)', t, e); }
    // a page that filled the screen keeps its height as a minimum: it grows with its content, never shrinks below the screen
    if (!/h/.test(t.hug || '') && t.h > 0) { try { inst.minHeight = t.h; } catch (e) { refuse(st, 'minHeight on an instance', t, e); } } }
  overrides(t, inst, st, ctx);
  setTexts(t, inst, st, t.comp);
  await nested(t, inst, [t.comp], ctx, st, t.comp);
  const groups = slotTargets(t, t.comp, {}), cleared = new Set();
  for (const f of Object.keys(groups)) {
    const done = new Set();
    for (const it of groups[f]) {
      const whole = it.carrier || it.node;
      if (done.has(whole)) continue;
      done.add(whole);
      const target = main ? stripMain(whole, main, opts.passed) : whole;
      if (!target) continue;
      let slot = await slotIn(inst, f);
      if (!slot) { // a wrapper has no slot of its own (Figma refuses a slot inside a nested slot): use its inner instance's
        for (const e of marksAfter(whole, t.comp, new Set((t.slot || []).map((x) => x.of)))) {
          const nest = inst.findOne((n) => n.type === 'INSTANCE' && n.name === e.of);
          slot = nest && (await slotIn(nest, e.f));
          if (slot) break;
        }
      }
      if (slot && !cleared.has(slot)) { cleared.add(slot); for (const k of [...slot.children]) k.remove(); } // the sample goes, the real content comes
      if (!slot) { st.missingSlots.push(t.comp + '.' + f + ' (carrier ' + (it.carrier ? it.carrier.w : 'none') + ', marks ' + marksAfter(whole, t.comp, new Set((t.slot || []).map((x) => x.of))).map((e) => e.of + '.' + e.f) + ', instances ' + inst.findAll((n) => n.type === 'INSTANCE').map((n) => n.name) + ')'); continue; }
      slot.visible = true;
      await build(target, slot, ctx, st, null, t);
    }
  }
  return inst;
}

async function build(t, parent, ctx, st, opts, pt) {
  st.nodes++;
  if (opts && opts.main) {
    const s = slotOf(t, opts.main);
    if (s) {
      if (!opts.slots.has(s.f)) {
        opts.slots.add(s.f); const sl = takeSlot(opts, s.f); parent.appendChild(sl); shapeSlot(sl, parent, st, t);
        if (t.flex && t.fit !== 'loose' && pt && pt.layout && pt.layout.dir === 'row') { try { sl.layoutSizingHorizontal = 'FILL'; } catch (e) { refuse(st, 'FILL (slot)', t, e); } }
        // a small slot keeps its sample (CardRow's icon, chevron) so a fresh component looks right; a big one stays empty, at least 48 high
        for (const k of [...sl.children]) k.remove();
        if (t.t !== 'frame' || (t.h <= 40 && t.w_ <= 120)) await build(t, sl, ctx, st, null, pt);
        else { try { sl.minHeight = 48; } catch (e) { refuse(st, 'minHeight on a slot', t, e); } }
      }
      return null;
    }
  }
  let n;
  if (t.comp && t.sig) {
    const comp = (await sigIndex(ctx)).get(t.comp + ':' + t.sig);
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
    // a row whose label is a text property must grow with a longer label
    if (opts && t.layout && t.layout.dir === 'row' && (t.c || []).some((k) => k.t === 'text' && k.prop)) n.primaryAxisSizingMode = 'AUTO';
    n.name = t.w || 'Frame';
    if (t.comp) { n.name += ' (unlinked)'; st.unlinked++; }
    for (const c of t.c || []) await build(c, n, ctx, st, opts, t);
  }
  fit(n, t, parent, pt, st);
  return n;
}
const newStats = () => ({ nodes: 0, instances: 0, unlinked: 0, boundPaints: 0, rawPaints: 0, refused: [], removed: [], missingSlots: [], nestedMismatch: [], approxJustify: 0, overrides: 0, missingIcons: [], missingImages: 0, fontFailed: [] });
const clear = (n) => { for (const c of [...n.children]) c.remove(); };
// A rebuilt component keeps its slot nodes: each createSlot adds a SLOT property, and re-runs would pile them up.
// A bare slot stacks nothing: its content would pile up at 0,0. It lays out like the parent it sits in.
function shapeSlot(sl, parent, st, t) {
  sl.fills = []; // a new slot is white
  const row = parent.layoutMode === 'HORIZONTAL';
  sl.layoutMode = row ? 'HORIZONTAL' : 'VERTICAL';
  // in a row an empty slot takes no room (an icon or a badge goes in); in a column it is as wide as the card
  // a parent without auto layout places the slot by x,y: there is nothing to size against
  if (parent.layoutMode && parent.layoutMode !== 'NONE') try { sl.layoutSizingHorizontal = row ? 'HUG' : 'FILL'; sl.layoutSizingVertical = 'HUG'; } catch (e) { refuse(st, 'slot sizing', t, e); }
}
function takeSlot(opts, f) {
  const label = slotLabel(opts.fields, f), sl = opts.keep.get(label) || opts.keep.get(f) || opts.comp.createSlot();
  opts.keep.delete(label); opts.keep.delete(f); sl.name = label;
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
  // a version the data no longer has goes away (its instances detach, and the next screen draw links the new one)
  const gone = pool.filter((x) => !comps.includes(x));
  for (const x of gone) { st.removed.push(x.name); x.remove(); }
  let texts = [];
  for (let i = 0; i < comps.length; i++) {
    const c = comps[i], v = def.variants[i];
    const keep = new Map(ownSlots(c).map((x) => [x.name, x]));
    keep.forEach((x) => c.appendChild(x));
    for (const x of [...c.children]) if (!keep.has(x.name) || x.type !== 'SLOT') x.remove();
    c.name = single && (!owner || owner.type === 'COMPONENT') ? name : v.name;
    applyStyle(c, v.tree, ctx, st); size(c, v.tree); hugIt(c, v.tree, st);
    const opts = { main: def.cls, comp: c, slots: new Set(), passed: new Set(), texts: [], keep, fields: def.slots || [] };
    // a component whose root is itself a text, icon or image: the root is drawn as the one child
    const kids = v.tree.t === 'frame' ? v.tree.c || [] : [{ ...v.tree, comp: undefined, sig: undefined, x: 0, y: 0 }];
    for (const ch of kids) await build(ch, c, ctx, st, opts, v.tree);
    // a wrapper (one nested instance, same size) must resize with its child
    const only = c.children.filter((k) => k.type !== 'SLOT');
    if (only.length === 1 && only[0].type === 'INSTANCE' && (v.tree.c || []).length === 1 && v.tree.c[0].comp) {
      const k = only[0];
      if (c.layoutMode && c.layoutMode !== 'NONE') { k.layoutSizingHorizontal = 'FILL'; k.layoutSizingVertical = 'FILL'; }
      else { // as wide as its card, as tall as the content in it
        c.layoutMode = 'VERTICAL'; c.itemSpacing = 0; c.paddingTop = c.paddingRight = c.paddingBottom = c.paddingLeft = 0;
        c.primaryAxisSizingMode = 'AUTO'; c.counterAxisSizingMode = 'FIXED';
        k.layoutSizingHorizontal = 'FILL';
        try { k.layoutSizingVertical = 'HUG'; } catch (e) { refuse(st, 'HUG (wrapper child), FILL instead', v.tree, e); k.layoutSizingVertical = 'FILL'; }
      }
    }
    // a slot this variant does not use is hidden (an empty slot keeps a 100 px placeholder); the variant name says so (leading=no)
    for (const f of def.slots || []) if (!opts.slots.has(f) && !opts.passed.has(f)) { opts.slots.add(f); const sl = takeSlot(opts, f); c.appendChild(sl); shapeSlot(sl, c, st, { w: def.cls + ' (unused slot)' }); sl.visible = false; }
    keep.forEach((x) => x.remove());
    const hint = opts.passed.size ? 'Put rows into the card inside it: select the card, then Content.' : '';
    c.description = [hint, def.doc, slotsLine([...opts.slots].length ? def.slots || [] : []), 'sig:' + v.sig].filter(Boolean).join('\n');
    sigs.set(def.cls + ':' + v.sig, c);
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
  // only the texts the matcher lists in textProps become properties; every other text is a plain layer with its own text per variant
  if (def.textProps) texts = texts.map((l) => l.filter((x) => x.prop && def.textProps.includes(x.prop)));
  const existing = textKeys(owner.componentPropertyDefinitions);
  const named = texts.map((list) => propNames(list.map((x) => x.prop)));
  named.forEach((names, v) => names.forEach((nm, i) => {
    if (existing[nm]) return;
    // the default is the sample text most variants have; a variant whose own text differs shows the default in the main (a placed instance sets its own)
    const tally = new Map();
    named.forEach((ns, w) => ns.forEach((m, j) => { if (m === nm) { const s = texts[w][j].n.characters; tally.set(s, (tally.get(s) || 0) + 1); } }));
    existing[nm] = owner.addComponentProperty(nm, 'TEXT', [...tally].sort((a, b) => b[1] - a[1])[0][0]);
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


// ---- page 02 layout: a tidy grid per section, label and one-line description above each set, an example beside slot widgets
const ROW_W = 2000, GAP_SETS = 80, MARGIN = 48;
async function mkLabel(parent, s, style, colour, ctx, width) {
  const n = figma.createText(); parent.appendChild(n);
  const st = ctx.styles[style];
  n.fontName = st ? st.fontName : { family: 'Montserrat', style: 'Regular' };
  n.characters = s;
  if (st) await n.setTextStyleIdAsync(st.id);
  n.fills = [paintFor({ v: colour }, ctx).paint];
  if (width) { n.textAutoResize = 'HEIGHT'; n.resize(width, n.height || 20); }
  n.name = '· ' + s.slice(0, 30);
  return n;
}
function gridVariants(set, maxW = 1100, gap = 24, pad = 24) {
  let x = pad, y = pad, rowH = 0, right = 0;
  for (const v of set.children) {
    if (x > pad && x + v.width > maxW) { x = pad; y += rowH + gap; rowH = 0; }
    v.x = x; v.y = y; x += v.width + gap; rowH = Math.max(rowH, v.height); right = Math.max(right, x - gap);
  }
  set.resize(right + pad, y + rowH + pad);
}
// a = {section, label?, intro, items:[{cls, doc, example?: tree}]}. Helper nodes ('· ', 'Example: ') are redrawn, components stay.
async function arrange(a) {
  const ctx = await getCtx();
  await sigIndex(ctx);
  const page = pageByPrefix('02');
  await figma.setCurrentPageAsync(page);
  const sec = page.children.find((n) => n.type === 'SECTION' && n.name === a.section), st = newStats(), missing = [];
  if (!sec) throw new Error('no section ' + a.section);
  for (const c of [...sec.children]) if (c.name.startsWith('· ') || c.name.startsWith('Example: ')) c.remove();
  const t1 = await mkLabel(sec, a.label || a.section, 'Type/title', 'Colour/text', ctx); t1.x = MARGIN; t1.y = 40;
  const t2 = await mkLabel(sec, a.intro, 'Type/body', 'Colour/textMuted', ctx, 1500); t2.x = MARGIN; t2.y = 84;
  let x = MARGIN, y = 84 + t2.height + 60, rowH = 0, right = 0;
  const placed = [];
  // tall things (WeekView, PageFrame) go last in their section
  const ownerOf = (it) => sec.children.find((n) => (n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') && n.name === a.section + '/' + it.cls);
  const tall = (it) => { const o = ownerOf(it); return o && o.height > 900 ? 1 : 0; };
  const items = a.items.map((it, i) => [it, i]).sort((p, q) => tall(p[0]) - tall(q[0]) || p[1] - q[1]).map((p) => p[0]);
  for (const it of items) {
    const owner = sec.children.find((n) => (n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') && n.name === a.section + '/' + it.cls);
    if (!owner) { missing.push(it.cls); continue; }
    if (owner.type === 'COMPONENT_SET') gridVariants(owner);
    let ex = null;
    if (it.example) { ex = await build(it.example, sec, ctx, st, null, null); ex.name = 'Example: ' + it.cls; }
    const cw = Math.max(420, owner.width + (ex ? 60 + ex.width : 0));
    if (x > MARGIN) { x = MARGIN; y += rowH + GAP_SETS; rowH = 0; } // one column: every widget on its own row, no empty areas
    const lab = await mkLabel(sec, it.cls, 'Type/section', 'Colour/text', ctx); lab.x = x; lab.y = y;
    const doc = await mkLabel(sec, it.hint || it.doc || ' ', 'Type/caption', 'Colour/textMuted', ctx, Math.max(360, Math.min(cw, 640))); doc.x = x; doc.y = y + lab.height + 4;
    const top = doc.y + doc.height + 16;
    owner.x = x; owner.y = top;
    if (ex) { ex.x = x + owner.width + 60; ex.y = top; }
    rowH = Math.max(rowH, top - y + Math.max(owner.height, ex ? ex.height : 0));
    right = Math.max(right, x + cw);
    x += cw + GAP_SETS;
    placed.push(owner.id);
  }
  sec.fills = [paintFor({ v: 'Colour/background' }, ctx).paint];
  sec.resizeWithoutConstraints(Math.max(right, ROW_W) + MARGIN, y + rowH + 60);
  return { id: sec.id, placed: placed.length, missing, unlinked: st.unlinked, missingSlots: st.missingSlots, missingIcons: st.missingIcons, nestedMismatch: st.nestedMismatch, fontFailed: st.fontFailed, refused: st.refused, w: sec.width, h: sec.height };
}
// Sections one under the other, in the given order.
async function stack(names) {
  const page = pageByPrefix('02');
  await figma.setCurrentPageAsync(page);
  let y = 0; const out = [];
  for (const nm of names) {
    const sec = page.children.find((n) => n.type === 'SECTION' && n.name === nm);
    if (!sec) { out.push(nm + ': missing'); continue; }
    sec.x = 0; sec.y = y; y += sec.height + 200; out.push(sec.id);
  }
  return out;
}
// The rectangles upload_assets leaves on the page: top-level nodes carrying one of these image hashes.
async function removeCarriers(hashes) {
  const page = pageByPrefix('02');
  await figma.setCurrentPageAsync(page);
  const gone = page.children.filter((n) => n.type !== 'SECTION' && Array.isArray(n.fills) && n.fills.some((f) => f.type === 'IMAGE' && hashes.includes(f.imageHash)));
  gone.forEach((n) => n.remove());
  return gone.length;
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

const PB = { arrange, stack, removeCarriers, setImages: async (m) => { (await getCtx()).images = m; }, context, upsertComponent, placeScreen, lint, propagationSelfTest, run, pure: { layoutProps, paintFor, isDefaultName, gradientPaint } };
return data && data.kind ? PB.run(data) : PB;

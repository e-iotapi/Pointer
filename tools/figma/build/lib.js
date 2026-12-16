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
// a size that may be a variable ({v}): its number in the default mode
const pn = (x, ctx) => { if (typeof x === 'number') return x; const v = x && x.v && ctx && ctx.vars[x.v], m = v && ctx.defMode[v.variableCollectionId]; return v && typeof (v.valuesByMode || {})[m] === 'number' ? v.valuesByMode[m] : 0; };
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
    ...(l.wrap && l.dir === 'row' ? { layoutWrap: 'WRAP', counterAxisSpacing: num(l.rowGap != null ? l.rowGap : l.gap) } : {}), // RenderWrap: the gap between lines is rowGap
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
const secBy = (page, ...names) => page.children.find((n) => n.type === 'SECTION' && names.includes(n.name));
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
// The exporter always gives a RenderFlex its `dir`. `gaps` (unequal distances) become spacer layers named `Space 12`, 1 px on the other axis,
// and itemSpacing 0, so one gap can be changed by hand. No spacer next to a slot child: that row lives in the slot, not here.
// a Figma layer has an id (and throws on unknown properties); a tree node has not
const isSpacer = (n) => !!n && (typeof n.id === 'string' ? /^Space \d+$/.test(n.name) : !!n.spacer);
const sameSlot = (a, b) => (a.slot || []).some((x) => (b.slot || []).some((y) => y.of === x.of && y.f === x.f));
const spacerNode = (g, row) => ({ t: 'frame', w: 'Space ' + Math.round(g), spacer: true, gap: g, row, x: 0, y: 0, w_: row ? g : 1, h: row ? 1 : g, c: [] });
function addSpacers(t) {
  const l = t.layout, k = t.c || [];
  if (!l || !l.gaps || !l.dir) return;
  const row = l.dir === 'row', out = [];
  k.forEach((c, i) => {
    out.push(c);
    const g = num(l.gaps[i]), nx = k[i + 1];
    // two rows of one slot field live inside that slot (their gap is the slot's); between two different fields the gap is ours
    if (nx && g > 0 && l.gaps.length === k.length - 1 && !sameSlot(c, nx)) out.push(spacerNode(g, row));
  });
  t.c = out; delete l.gaps; l.gap = 0;
}
// A Space/* variable whose value is this number, else null.
const spaceVar = (ctx, g) => Object.values(ctx.vars).find((v) => v.name.startsWith('Space/') && (v.valuesByMode || {})[ctx.defMode[v.variableCollectionId]] === g) || null;
// Several children in one aligned column that never overlap and no direction from the emitter (a ListView, a page): a column.
// Exact, no guessing: padding = the first child's offsets, gaps = the true distances.
function stackColumn(t) {
  const k = t.c || [];
  if (t.t !== 'frame' || k.length < 2 || t.layout || t.scroll || k.some((c) => ![c.x, c.y, c.w_, c.h].every(Number.isFinite))) return;
  const s2 = [...k].sort((a, b) => a.y - b.y), x = s2[0].x;
  if (s2.some((c) => Math.abs(c.x - x) > 0.6)) return;
  const gaps = s2.slice(1).map((c, i) => c.y - (s2[i].y + s2[i].h));
  if (gaps.some((g) => g < -0.6)) return;
  const g2 = gaps.map((g) => (g <= 0.5 ? 0 : g)), same = g2.every((g) => Math.abs(g - g2[0]) < 0.6), maxW = Math.max(...s2.map((c) => c.w_)), last = s2[s2.length - 1];
  t.c = s2;
  t.layout = { dir: 'col', inferred: true, cross: 'start', pad: [Math.max(0, s2[0].y), Math.max(0, t.w_ - x - maxW), Math.max(0, t.h - last.y - last.h), Math.max(0, x)], ...(same ? { gap: g2[0] || 0 } : { gaps: g2 }) };
}
// A painter drawn over one real child (DashedOutline: the dashed border over its content): the child decides the size,
// the picture is an absolutely placed layer that stretches with the box.
function overlay(t) {
  const k = t.c || [];
  const cover = (c) => c.t === 'image' && Math.abs(num(c.x)) < 0.6 && Math.abs(num(c.y)) < 0.6 && Math.abs(c.w_ - t.w_) < 0.6 && Math.abs(c.h - t.h) < 0.6;
  if (t.t !== 'frame' || t.layout || t.scroll || k.length < 2 || k.filter((c) => !cover(c)).length !== 1 || !k.some(cover)) return;
  k.filter(cover).forEach((c) => { c.abs = true; });
  const kid = k.find((c) => !c.abs);
  t.layout = { pad: [Math.max(0, kid.y), Math.max(0, t.w_ - kid.x - kid.w_), Math.max(0, t.h - kid.y - kid.h), Math.max(0, kid.x)] };
}
// A hugging box that is larger than its content on an axis (MonthGrid rows: 38 high, children 32 at y 3, no padding): the offsets are its padding.
function hugPad(t, ctx) {
  const l = t.layout, k = (t.c || []).filter((c) => !c.abs);
  if (!l || !l.dir || !k.length || l.wrap || k.some((c) => c.spacer)) return;
  const pad = l.pad ? l.pad.slice() : [0, 0, 0, 0];
  for (const [hg, pos, ext, tot, a, b] of [['h', 'y', 'h', t.h, 0, 2], ['w', 'x', 'w_', t.w_, 3, 1]]) {
    if (!(t.hug || '').includes(hg) || pn(pad[a], ctx) || pn(pad[b], ctx)) continue;
    const lo = Math.min(...k.map((c) => c[pos])), hi = Math.max(...k.map((c) => c[pos] + c[ext]));
    if (![lo, hi, tot].every(Number.isFinite) || lo < 0 || tot - hi < 0 || (lo < 0.5 && tot - hi < 0.5)) continue;
    pad[a] = lo; pad[b] = tot - hi;
  }
  l.pad = pad;
}
// where one child sits on an axis of a padded box: at the start padding, centred (even on both sides), else at the end
const place = (off, size, total, padStart) => (Math.abs(off - padStart) < 0.6 ? 'start' : Math.abs(off - (total - size) / 2) < 0.6 ? 'center' : off < total - size - off ? 'start' : 'end');
// A one-line text in a row that is far wider than its words and ends where the next sibling begins (one gap), or at the box's inner edge,
// is an Expanded text (SearchBox: "calc" in 266 px): it fills, so it follows its row.
function inferExpanded(t, ctx) {
  const l = t.layout, k = (t.c || []).filter((c) => !c.abs && !c.spacer);
  if (!l || l.dir !== 'row' || l.wrap || k.length < 2) return;
  const pad = l.pad || [0, 0, 0, 0], g = pn(l.gap, ctx || CTX);
  k.forEach((c, i) => {
    if (c.t !== 'text' || c.flex || (c.hug || '').includes('w') || !(c.text.lines <= 1)) return;
    if (!(c.w_ > c.text.s.length * (c.text.size || 14) * 0.62 + 12)) return;
    const nx = k[i + 1], end = c.x + c.w_;
    if (nx ? Math.abs(nx.x - end - g) < 0.6 : Math.abs(t.w_ - pn(pad[1], ctx || CTX) - end) < 0.6) c.flex = 1;
  });
}
// D. A column without padding whose children stand at other offsets than its start padding (ScrollContent: children at x 20, one at x 0 with its own padding):
// such a child gets a plain wrapper that fills the column, with the offsets as padding. Screens only: the mains of page 02 stay as they are.
function offsetKids(t, ctx) {
  const l = t.layout;
  if (!ctx || !ctx.inScreen || t.t !== 'frame' || !l || l.dir !== 'col' || l.wrap || (l.cross && l.cross !== 'start' && l.cross !== 'stretch')) return;
  const pad = l.pad || [0, 0, 0, 0];
  if (pn(pad[1], ctx) || pn(pad[3], ctx)) return; // the column has its own side padding
  const k = t.c || [];
  if (!k.some((c) => !c.abs && !c.spacer && Number.isFinite(c.x) && c.x > 0.6 && !c.slot) || !k.some((c) => Math.abs(num(c.x)) < 0.6 && c.w_ > t.w_ - 0.6)) return; // a mix: some at the edge, some inside
  t.c = k.map((c) => {
    if ((c.t !== 'frame' && c.t !== 'text') || c.abs || c.spacer || c.slot || !Number.isFinite(c.x) || !(c.x > 0.6) || !(c.w_ > 0) || t.w_ - c.x - c.w_ < -0.6) return c;
    const w = { t: 'frame', w: 'Offset', x: 0, y: c.y, w_: t.w_, h: c.h, hug: 'h', layout: { dir: 'col', cross: 'stretch', gap: 0, pad: [0, Math.max(0, t.w_ - c.x - c.w_), 0, c.x] }, c: [{ ...c, x: c.x, y: 0 }] };
    for (const f of Object.keys(c)) if (f[0] === '_' && f !== '_id') w[f] = c[f]; // two layers with one _id confuse measure()
    return w;
  });
}
// H. A row whose clipped or scrolling child is exactly as wide as the row's inside minus its hugging siblings and the gaps (SemesterPills: 276 + 74 = 350):
// that child takes what the siblings leave, so the strip follows the row's width.
function fillStrip(t, ctx) {
  const l = t.layout, k = (t.c || []).filter((c) => !c.abs && !c.spacer);
  if (!l || l.dir !== 'row' || l.wrap || k.length < 2 || k.some((c) => c.flex)) return;
  const pad = l.pad || [0, 0, 0, 0], inner = t.w_ - pn(pad[1], ctx || CTX) - pn(pad[3], ctx || CTX), g = pn(l.gap, ctx || CTX);
  const hit = k.filter((c) => c.t === 'frame' && (c.clip || c.scroll) && !(c.hug || '').includes('w'));
  if (hit.length !== 1 || !k.every((c) => c === hit[0] || (c.hug || '').includes('w'))) return;
  const used = k.reduce((a, c) => a + c.w_, 0) + g * (k.length - 1);
  if (Math.abs(used - inner) < 0.6) hit[0].flex = 1;
}
// G. A row of N >= 5 children that stand at the centres of N equal cells (MonthGrid: 7 days in 330, circles 32 wide): seven equal cells that fill the row,
// each child centred in its cell, so every day stands under its weekday at any width. An empty flex child is already a cell.
function cellRow(t) {
  const l = t.layout, k = (t.c || []).filter((c) => !c.abs);
  if (!l || l.dir !== 'row' || l.wrap || (l.main && l.main !== 'start') || k.length < 5 || k.length !== (t.c || []).length || !(t.w_ > 0) || k.some((c) => c.spacer || c.t === 'text')) return;
  const cw = t.w_ / k.length, pad = l.pad || [0, 0, 0, 0];
  if (pad.some((p) => p && (typeof p !== 'number' || p > 0.6))) return;
  if (!k.every((c, i) => [c.x, c.w_].every(Number.isFinite) && Math.abs(c.x + c.w_ / 2 - (i + 0.5) * cw) < 0.7)) return;
  if (!k.some((c) => !c.flex && c.w_ < cw - 1) || k.some((c) => !c.flex && c.w_ > cw + 0.6)) return;
  t.c = k.map((c, i) => (c.flex ? c : { t: 'frame', w: 'Cell', x: i * cw, y: c.y, w_: cw, h: c.h, flex: 1, layout: { dir: 'row', main: 'center', cross: 'center', gap: 0 }, c: [{ ...c, x: (cw - c.w_) / 2, y: 0 }] }));
  delete l.gaps; l.gap = 0;
}
// E. A row (column) at its start whose first child stands inside: that offset is the start padding (MonthGrid: circles at x 7.57).
function startPad(t, ctx) {
  const l = t.layout, k = (t.c || []).filter((c) => !c.abs);
  if (!l || !l.dir || l.wrap || !k.length || (l.main && l.main !== 'start') || k.some((c) => c.spacer)) return;
  const row = l.dir === 'row', pad = l.pad ? l.pad.slice() : [0, 0, 0, 0], [i, pos] = row ? [3, 'x'] : [0, 'y'];
  if (pn(pad[i], ctx) || k.some((c) => c.flex) || !Number.isFinite(k[0][pos]) || !(k[0][pos] > 0.6)) return;
  if (Math.abs(k[0][pos] - Math.min(...k.map((c) => c[pos]))) > 0.6) return;
  pad[i] = k[0][pos]; l.pad = pad;
}
// F. A row whose children all centre on the row's middle (a text 21 high in 34): cross-axis centre.
function inferCross(t) {
  const l = t.layout, k = (t.c || []).filter((c) => !c.abs && !c.spacer);
  if (!l || l.dir !== 'row' || (l.cross && l.cross !== 'start') || !k.length || !(t.h > 0)) return;
  if (k.every((c) => Number.isFinite(c.y) && c.h >= 0 && Math.abs(c.y + c.h / 2 - t.h / 2) < 0.6) && k.some((c) => c.h < t.h - 1)) l.cross = 'center';
}
function fixLayout(t, ctx) {
  if (t.scroll) { delete t.layout; t.clip = true; return; } // a scroll area: a clipped frame, its content at its true (negative) offset
  overlay(t);
  // one child in a box that hugs it, with no layout from the emitter: a box with exact padding round that child
  const only = (t.c || []).filter((c) => !c.abs);
  if (!t.layout && t.t === 'frame' && only.length === 1 && /[wh]/.test(t.hug || '') && [only[0].x, only[0].y, only[0].w_, only[0].h].every(Number.isFinite)) {
    const kid = only[0];
    t.layout = { pad: [Math.max(0, kid.y), Math.max(0, t.w_ - kid.x - kid.w_), Math.max(0, t.h - kid.y - kid.h), Math.max(0, kid.x)] };
  }
  stackColumn(t);
  inferExpanded(t, ctx);
  fillStrip(t, ctx);
  offsetKids(t, ctx);
  cellRow(t);
  startPad(t, ctx);
  inferCross(t);
  addSpacers(t);
  hugPad(t, ctx);
  const l = t.layout;
  if (!l || l.dir) return;
  const k = (t.c || []).filter((c) => !c.abs);
  if (k.length !== 1) { delete t.layout; return; }
  // a padded Container without a direction and one child. A child exactly as wide as the inside, in a box that does not hug that way, fills it;
  // else a row: centred where the child is centred, at the start where it is not.
  const kid = k[0], pad = l.pad || [0, 0, 0, 0], inner = t.w_ - pn(pad[1], ctx) - pn(pad[3], ctx);
  const px = place(kid.x, kid.w_, t.w_, pn(pad[3], ctx)), py = place(kid.y, kid.h, t.h, pn(pad[0], ctx));
  const narrow = kid.comp && kid.w_ < inner * 0.85 && px === 'center'; // a widget the app keeps narrower and centred (AppNav, 420 in 768) does not stretch
  const fills = !narrow && ((kid.slot && kid.slot.length) || (Math.abs(kid.w_ - inner) < 0.6 && !/w/.test(t.hug || '')));
  t.layout = fills ? { ...l, dir: 'col', main: py, cross: 'stretch', gap: 0 } : { ...l, dir: 'row', main: px, cross: py, gap: 0 };
}
function applyStyle(n, t, ctx, st) {
  fixLayout(t, ctx);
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
    if (t.layout.wrap && t.layout.dir === 'row') bindNum(n, 'counterAxisSpacing', t.layout.rowGap != null ? t.layout.rowGap : t.layout.gap, ctx, st);
    ['paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft'].forEach((f, i) => bindNum(n, f, (t.layout.pad || [])[i], ctx, st));
  } else n.layoutMode = 'NONE';
}
// a box of width or height 0 (Expanded(child: SizedBox())) must not keep Figma's default 100
const size = (n, t) => { if (t.w_ >= 0 && t.h >= 0) n.resize(Math.max(t.w_, 0.01), Math.max(t.h, 0.01)); };

// What Figma refused is never silent: it goes to st.refused with the widget it was for.
const refuse = (st, what, t, e) => st.refused.push(what + ' on ' + (t.w || t.t) + (t.src ? ' (' + t.src + ')' : '') + (e && e.message ? ': ' + String(e.message).slice(0, 80) : ''));

// `hug` (w, h, wh): the app let the box choose that size; `maxW`: it fills its parent up to that width and is centred.
// `ex` = the axes an explicit FILL already took (Expanded, stretch, maxW): hug leaves those alone.
function hugIt(n, t, st, ex = {}) {
  const h = t.hug || '';
  // Figma refuses HUG on a frame without auto layout (a Stack): it keeps the measured size
  const canHug = n.type === 'TEXT' || (n.layoutMode !== 'NONE' && !(n.children && !n.children.length));
  try {
    if (canHug && /w/.test(h) && !ex.w) n.layoutSizingHorizontal = 'HUG';
    if (canHug && /h/.test(h) && !ex.h) n.layoutSizingVertical = 'HUG';
  } catch (e) { refuse(st, 'HUG', t, e); }
  // a minimum comes with hug: HUG plus minHeight 44 is 44 high with a short text and grows with two lines
  if (t.min) {
    try { if (t.min[0] > 0) n.minWidth = t.min[0]; if (t.min[1] > 0) n.minHeight = t.min[1]; } catch (e) { refuse(st, 'min size', t, e); }
  }
  if (t.maxW) {
    try { n.layoutSizingHorizontal = 'FILL'; } catch (e) { refuse(st, 'FILL for maxW', t, e); }
    try { n.maxWidth = t.maxW; } catch (e) { refuse(st, 'maxWidth', t, e); }
  }
}

// Place a built node in its parent: absolute position, or an explicit FILL (Expanded, stretch, maxW, a row in a vertical slot).
// Else HUG when the tree says so, else it keeps the size resize() gave it (FIXED, the app's size). Nothing is guessed from the sizes.
function fit(n, t, parent, pt, st) {
  const ex = fit0(n, t, parent, pt, st);
  hugIt(n, t, st, ex);
}
// a text of several lines as wide as its column's inside: the column's width is not the text's, so a longer text must wrap, not grow
function wrapsInColumn(t, pt) {
  if (!pt || !pt.layout || pt.layout.dir !== 'col' || t.t !== 'text' || !t.text) return false;
  // a text the page can change (a property) in a column that takes its width from outside wraps too, whatever the sample was
  if (t.prop && pt.flex && pt.fit !== 'loose' && !/w/.test(pt.hug || '')) return true;
  // a text that may wrap, in a column with a bounded width and start or stretch alignment, fills it even when the sample has one line
  if (t.text.maxLines !== 1 && (!pt.layout.cross || pt.layout.cross === 'start' || pt.layout.cross === 'stretch') && !/w/.test(pt.hug || '')) return true;
  if (!(t.text.lines > 1)) return false;
  const pad = pt.layout.pad || [0, 0, 0, 0];
  return Math.abs(t.w_ - (pt.w_ - pn(pad[1], CTX) - pn(pad[3], CTX))) < 0.6;
}
function sharesRow(t, pt) {
  const k = (pt.c || []).filter((c) => !c.abs);
  if (k.length < 2 || !k.includes(t) || k.some((c) => c.t !== 'frame' || !(c.w_ > 0) || Math.abs(c.w_ - k[0].w_) > 2)) return false;
  return (k[k.length - 1].x + k[k.length - 1].w_ - k[0].x) >= 0.97 * pt.w_ - 8;
}
function fit0(n, t, parent, pt, st) {
  const ex = { w: !!t.maxW, h: false }, hug = t.hug || '';
  const pl = parent.layoutMode;
  if (t.abs && pl && pl !== 'NONE') { try { n.layoutPositioning = 'ABSOLUTE'; n.x = t.x; n.y = t.y; n.constraints = { horizontal: 'STRETCH', vertical: 'STRETCH' }; } catch (e) { refuse(st, 'absolute layer', t, e); } return { w: true, h: true }; }
  if (!pl || pl === 'NONE') {
    if (t.x != null) { n.x = t.x; n.y = t.y; }
    // a box with equal margins left and right in a parent without auto layout follows the parent's width (STRETCH), so it fills at 768 and 1440
    if (t.t === 'frame' && pt && t.x != null && t.w_ >= 0.85 * pt.w_ && !/w/.test(hug) && Math.abs(2 * t.x + t.w_ - pt.w_) < 1.2) { try { n.constraints = { horizontal: 'STRETCH', vertical: 'MIN' }; } catch (e) { refuse(st, 'STRETCH', t, e); } }
    return ex;
  }
  const fill = (axis, explicit) => {
    if (!explicit && hug.includes(axis)) return;
    try { axis === 'w' ? (n.layoutSizingHorizontal = 'FILL') : (n.layoutSizingVertical = 'FILL'); if (explicit) ex[axis] = true; } catch (e) { refuse(st, 'FILL', t, e); }
  };
  // rows placed in a vertical slot fill its width (the slot is Figma's, the app's parent is not known here)
  if (parent.type === 'SLOT' && pl === 'VERTICAL') fill('w', false);
  // an Expanded or Flexible-tight child fills its parent's main axis
  // a flex child of a column we inferred (the app had none: PageFrame's header, 49 high) has nothing to fill
  if (t.flex && t.fit !== 'loose' && pt && pt.layout && !pt.layout.inferred) fill(pt.layout.dir === 'row' ? 'w' : 'h', true);
  if (t.wide && pt && pt.layout && pt.layout.dir) {
    const k = (pt.c || []).filter((c) => !c.abs && !c.spacer), p = pt.layout.pad || [0, 0, 0, 0], row = pt.layout.dir === 'row';
    const inner = row ? pt.w_ - pn(p[1], CTX) - pn(p[3], CTX) : pt.w_ - pn(p[1], CTX) - pn(p[3], CTX);
    const used = row ? k.reduce((a, c) => a + c.w_, 0) + pn(pt.layout.gap, CTX) * (k.length - 1) : t.w_;
    if (Math.abs(used - inner) < 1.5) fill(row ? 'w' : 'w', true);
  }
  if (!pt || !pt.layout || n.type === 'SLOT') return ex;
  if (pt.layout.cross === 'stretch') fill(pt.layout.dir === 'row' ? 'h' : 'w', true);
  else if (wrapsInColumn(t, pt)) fill('w', true);
  // equal boxes that together span their row (segmented tabs, pills of the same width) share its width at 768 and 1440
  else if (t.t === 'frame' && pt.layout.dir === 'row' && !/w/.test(hug) && sharesRow(t, pt)) fill('w', true);
  // a box as wide as its column's inner width fills it, so it follows the column at 768 and 1440 (the app's box did)
  else if (t.t === 'frame' && pt.layout.dir === 'col' && !/w/.test(hug)) {
    const pad = pt.layout.pad || [0, 0, 0, 0];
    if (t.w_ > 0 && Math.abs(t.w_ - (pt.w_ - pn(pad[1], CTX) - pn(pad[3], CTX))) < 0.6) fill('w', true);
  }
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

// Style ranges of a text with several styles. Setting `characters` wipes them, so this runs again after every text change.
// A WidgetSpan is one character (U+FFFC). Every span's font is loaded before its range is set.
async function applySpans(n, tx, ctx, st) {
  if (!tx.spans || !tx.spans.length) return;
  let i = 0;
  for (const sp of tx.spans) {
    const a = i, b = (i += sp.s.length), w = sp.weight != null ? sp.weight : tx.weight, fam = FAMILY[sp.family || tx.family] || sp.family || tx.family || 'Montserrat';
    if (b <= a) continue;
    if (sp.weight != null || sp.family) { if (await ensureFont(fam, FONT_STYLE[w] || 'Regular')) n.setRangeFontName(a, b, { family: fam, style: FONT_STYLE[w] || 'Regular' }); else st.fontFailed.push(fam + ' ' + w); }
    if (sp.size != null) n.setRangeFontSize(a, b, sp.size);
    if (sp.color && (sp.color.hex || (sp.color.v && ctx.vars[sp.color.v]))) { const r = paintFor(sp.color, ctx); n.setRangeFills(a, b, [r.paint]); r.bound ? st.boundPaints++ : st.rawPaints++; }
  }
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
  if (tx.underline || tx.strike) n.textDecoration = tx.underline ? 'UNDERLINE' : 'STRIKETHROUGH'; // shortcut: no decoration colour, one of the two

  if (tx.color) { const r = paintFor(tx.color, ctx); n.fills = [r.paint]; r.bound ? st.boundPaints++ : st.rawPaints++; }
  await applySpans(n, tx, ctx, st);
  if (t.w_ > 0) {
    const lineH = (tx.size || 14) * (tx.lh && tx.lh < 5 ? tx.lh : 1.3);
    const one = tx.lines != null ? tx.lines <= 1 : t.h <= lineH * 1.5 && !/\n/.test(tx.s);
    // filled = an explicit FILL will follow (tight flex, stretch); `cut` = the app really cut the text. maxLines alone only means it could.
    const filled = pt && pt.layout && ((t.flex && t.fit !== 'loose') || pt.layout.cross === 'stretch' || wrapsInColumn(t, pt));
    if (!one || t.cut || tx.cut || tx.fixedW || filled) { // the app's width, the height follows the text; Figma truncates only with a fixed or filled width
      n.textAutoResize = 'HEIGHT'; n.resize(t.w_, n.height || t.h || 1);
      if (tx.maxLines) { if (tx.ellipsis) n.textTruncation = 'ENDING'; n.maxLines = tx.maxLines; } // truncation first: Figma resets maxLines to 1 when it is switched on
    } else {
      n.textAutoResize = 'WIDTH_AND_HEIGHT'; // one line stays one line, whatever the text
      // a left text whose box is wider than its words keeps the box (a field's hint, a search box): it fills where its neighbours leave room, else it is that wide
      if (!tx.align && t.w_ > n.width + 4) { t.wide = true; n.textAutoResize = 'HEIGHT'; n.resize(t.w_, n.height); }
    }
    // a text style carries no line height of its own: the app's line height is the truth, so a different height is set per layer
    const lines = tx.lines > 0 ? tx.lines : one ? 1 : 0;
    if (lines && t.h > 0 && t.h / lines <= (tx.size || 14) * 3 && Math.abs(n.height - t.h) > 0.6) n.lineHeight = { unit: 'PIXELS', value: t.h / lines };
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
  fixLayout(tc, { ...ctx, inScreen: false }); // a placed widget has the main's layers: no Offset wrappers in it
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
  // a component that is one picture, text or icon has that one layer: it takes this placement's size, text and colour, and is never hidden
  if (['text', 'icon', 'image'].includes(t.t) && !(t.c || []).length) {
    const one = node.children.filter((k) => k.type !== 'SLOT' && !isSpacer(k));
    const ref = one.length === 1 && t.t === 'text' && one[0].componentPropertyReferences && one[0].componentPropertyReferences.characters;
    if (ref && node.componentProperties && node.componentProperties[ref]) { node.setProperties({ [ref]: t.text.s }); await applySpans(one[0], t.text, ctx, st); }
    if (one.length === 1) { await nestedPair({ ...t, comp: undefined, sig: undefined }, one[0], owners, ctx, st, path); return; }
  }
  const exp = [], seen = new Set(), sp = (t.c || []).filter(isSpacer);
  for (const c of t.c || []) {
    if (isSpacer(c)) continue;
    const sl = c.slot || [];
    if (sl.some((s) => s.of === owners[owners.length - 1])) { const f = sl.find((s) => s.of === owners[owners.length - 1]).f; if (!seen.has(f)) { seen.add(f); exp.push(null); } }
    else if (sl.some((s) => owners.includes(s.of))) continue;
    else exp.push(c);
  }
  // an instance shows every slot of its component, used or not: pair the tree's nodes with the plain children only
  const kids = node.children.filter((k) => k.type !== 'SLOT' && !isSpacer(k)), want = exp.filter(Boolean);
  // a leaf in the tree (a painted mark, a bar) keeps whatever its main draws: not a mismatch
  if (want.length && want.length !== kids.length) st.nestedMismatch.push(`${path}: tree has ${want.length} nodes, instance has ${kids.length}`);
  for (let i = 0; i < Math.min(want.length, kids.length); i++) await nestedPair(want[i], kids[i], owners, ctx, st, path + '/' + (want[i].w || want[i].t));
  for (let i = want.length; i < kids.length; i++) kids[i].visible = false;
  // this placement's own gaps: the spacer layers (same order) take its sizes
  node.children.filter(isSpacer).forEach((k, i) => { if (sp[i]) { sp[i].row ? k.resize(sp[i].w_, k.height) : k.resize(k.width, sp[i].h); k.name = sp[i].w; } });
}
async function nestedPair(tc, ic, owners, ctx, st, path) {
  const bad = (why) => st.nestedMismatch.push(path + ': ' + why);
  reg(st, ic, tc);
  overrides(tc, ic, st, ctx);
  if (tc.t === 'text' && !(tc.comp && tc.sig && ic.type === 'INSTANCE')) {
    if (ic.type !== 'TEXT') return bad('text vs ' + ic.type);
    if (!(ic.componentPropertyReferences && ic.componentPropertyReferences.characters) && ic.characters !== tc.text.s) { ic.characters = tc.text.s; await applySpans(ic, tc.text, ctx, st); }
  } else if (tc.t === 'icon' && !(tc.comp && tc.sig && ic.type === 'INSTANCE')) {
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
      if (comp) { ic.swapComponent(comp); overrides(tc, ic, st, ctx); } else return bad('no component for sig ' + tc.sig); // a swap resets the overrides: put them back
    }
    // a component that is one picture (Bar) takes this placement's size: a card wider than the sample's gets a wider bar
    if (tc.t === 'image' && ic.layoutPositioning !== 'ABSOLUTE' && tc.w_ > 0 && tc.h > 0 && (Math.abs(ic.width - tc.w_) > 0.5 || Math.abs(ic.height - tc.h) > 0.5)) ic.resize(tc.w_, tc.h);
    await setTexts(tc, ic, st, path, ctx);
    await nested(tc, ic, owners.concat(tc.comp), ctx, st, path);
    // content the outer widget passed into this inner component's slot (a row inside its own card): it is this placement's, not the main's sample
    await fillSlots(tc, ic, ctx, st, null, path);
  } else if (tc.t === 'image') { // the main holds a sample picture: this placement has its own size and picture
    if (ic.type !== 'RECTANGLE') return bad('image vs ' + ic.type);
    if (ic.layoutPositioning !== 'ABSOLUTE' && tc.w_ > 0 && tc.h > 0 && (Math.abs(ic.width - tc.w_) > 0.5 || Math.abs(ic.height - tc.h) > 0.5)) ic.resize(tc.w_, tc.h);
    const hash = ctx.images && ctx.images[tc.image];
    if (hash && figma.getImageByHash(hash)) ic.fills = [{ type: 'IMAGE', imageHash: hash, scaleMode: 'FILL' }];
  }
  else if (!ic.children) bad('frame vs ' + ic.type);
  else await nested(tc, ic, owners, ctx, st, path);
}

async function setTexts(t, inst, st, path, ctx) {
  const keys = textKeys(inst.componentProperties), tx = collectTexts(t, []), names = propNames(tx.map((x) => x.prop)), props = {};
  // a text that is not a property keeps its own layer: set the text on it (same order as the tree)
  const layers = inst.findAll((n) => { if (n.type !== 'TEXT') return false; for (let p = n.parent; p && p.id !== inst.id; p = p.parent) if (p.type === 'INSTANCE') return false; return true; });
  const styled = [];
  // a text is a property only where its layer is bound to one (the component's textProps); every other text goes to its own layer
  const ref = (l) => l.componentPropertyReferences && l.componentPropertyReferences.characters;
  tx.forEach((x, i) => {
    const l = layers.length === tx.length ? layers[i] : null;
    if (l) {
      if (ref(l) && inst.componentProperties[ref(l)] && inst.componentProperties[ref(l)].type === 'TEXT') { props[ref(l)] = x.text.s; if (x.text.spans) styled.push([x, ref(l)]); }
      else { l.characters = x.text.s; if (x.text.spans) styled.push([x, l]); }
    } else if (x.prop && keys[x.prop]) { props[keys[x.prop]] = x.text.s; if (x.text.spans) styled.push([x, keys[x.prop]]); }
    else st.nestedMismatch.push(`${path}: no text property "${names[i]}"`);
  });
  if (Object.keys(props).length) {
    try { inst.setProperties(props); } catch (e) { // one refused property must not lose the others: say which
      for (const k of Object.keys(props)) { try { inst.setProperties({ [k]: props[k] }); } catch (e2) { refuse(st, 'text property ' + k.split('#')[0], t, e2); } }
    }
  }
  // `characters` wipes the ranges: put them back
  for (const [x, k] of styled) {
    const layer = typeof k === 'string' ? inst.findOne((n) => n.type === 'TEXT' && n.componentPropertyReferences && n.componentPropertyReferences.characters === k) : k;
    if (layer) await applySpans(layer, x.text, ctx, st);
  }
}

// Put the rows a placement passed into the slots of its instance: the same for a built instance and a nested one (`opts` only in a main).
async function fillSlots(t, inst, ctx, st, opts, path) {
  const main = opts && opts.main;
  const groups = slotTargets(t, t.comp, {}), cleared = new Set(), gapMemo = new Map();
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
      if (!slot) { st.missingSlots.push((path || t.comp) + '.' + f + ' (carrier ' + (it.carrier ? it.carrier.w : 'none') + ', marks ' + marksAfter(whole, t.comp, new Set((t.slot || []).map((x) => x.of))).map((e) => e.of + '.' + e.f) + ', instances ' + inst.findAll((n) => n.type === 'INSTANCE').map((n) => n.name) + ')'); continue; }
      slot.visible = true;
      // the true distance between this row and the one before it in the slot (a column or a row, like its parent):
      // all equal = the slot's itemSpacing; else 0 and a `Space N` layer between
      const row = slot.layoutMode === 'HORIZONTAL';
      if (!gapMemo.has(slot)) {
        const ws = [...new Set(groups[f].map((x) => x.carrier || x.node))], gl = ws.slice(1).map((w2, i2) => (row ? w2._ax - (ws[i2]._ax + ws[i2].w_) : w2._ay - (ws[i2]._ay + ws[i2].h)));
        const eq = gl.every((g) => Math.abs(g - gl[0]) < 0.6);
        slot.itemSpacing = eq && gl.length && gl[0] > 0.5 ? gl[0] : 0;
        gapMemo.set(slot, { gl: eq ? [] : gl.map((g) => (g > 0.5 ? g : 0)), n: 0 });
      }
      const gm = gapMemo.get(slot);
      if (gm.n > 0 && gm.gl[gm.n - 1] > 0) await build(spacerNode(gm.gl[gm.n - 1], row), slot, ctx, st, null, null);
      gm.n++;
      await build(target, slot, ctx, st, null, t);
    }
  }
}

const sameSize = (a, b) => Math.abs(a.w_ - b.w_) < 0.6; // a wrapper's one child is as wide as it (a chip in a wrap row is not a wrapper)
async function buildInstance(t, comp, parent, ctx, st, opts) {
  const inst = comp.createInstance();
  parent.appendChild(inst);
  inst.name = t.comp || t.w;
  if (t.src) inst.annotations = [{ label: 'src: ' + t.src }];
  st.instances++;
  const main = opts && opts.main;
  if (main && Object.keys(inst.componentProperties || {}).length) { try { inst.isExposedInstance = true; } catch (e) { refuse(st, 'isExposedInstance', t, e); } } // its properties show in the parent's sidebar
  // an instance starts at its main's size: give it the size the tree has, and let it grow with what goes into a slot
  if (t.w_ > 0 && t.h > 0) inst.resize(t.w_, t.h); // always: it makes both axes FIXED, whatever the main hugs; hug and min come after
  if (inst.findOne((n) => n.type === 'SLOT')) { try { inst.layoutSizingVertical = 'HUG'; } catch (e) { refuse(st, 'HUG (instance with a slot)', t, e); }
    // a page that filled the screen keeps its height as a minimum: it grows with its content, never shrinks below the screen
    if (!/h/.test(t.hug || '') && t.h > 0) { try { inst.minHeight = t.h; } catch (e) { refuse(st, 'minHeight on an instance', t, e); } } }
  overrides(t, inst, st, ctx);
  await setTexts(t, inst, st, t.comp, ctx);
  await nested(t, inst, [t.comp], ctx, st, t.comp);
  await fillSlots(t, inst, ctx, st, opts);
  return inst;
}

async function build(t, parent, ctx, st, opts, pt) {
  st.nodes++;
  if (opts && opts.main) {
    const s = slotOf(t, opts.main);
    if (s) {
      if (!opts.slots.has(s.f)) {
        opts.slots.add(s.f); const sl = takeSlot(opts, s.f); parent.appendChild(sl); shapeSlot(sl, parent, st, t); sl.visible = true; // a kept slot of an older draw may still be hidden
        if (t.flex && t.fit !== 'loose' && pt && pt.layout && pt.layout.dir === 'row') { try { sl.layoutSizingHorizontal = 'FILL'; } catch (e) { refuse(st, 'FILL (slot)', t, e); } }
        // a small slot keeps its sample (CardRow's icon, chevron) so a fresh component looks right; a big one stays empty, at least 48 high
        for (const k of [...sl.children]) k.remove();
        if (t.t !== 'frame' || (t.h <= 48 && t.w_ <= 120)) await build(t, sl, ctx, st, null, pt);
        else (st.emptySlots = st.emptySlots || []).push(t); // no minimum on the slot: an instance cannot override it, and an empty slot is 100 px high in Figma anyway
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
    n.name = t.w || 'Frame';
    if (t.spacer) { const v = spaceVar(ctx, t.gap); if (v) try { n.setBoundVariable(t.row ? 'width' : 'height', v); st.boundPaints++; } catch (e) { refuse(st, 'bind spacer', t, e); } }
    if (t.comp) { n.name += ' (unlinked)'; st.unlinked++; }
    for (const c of t.c || []) await build(c, n, ctx, st, opts, t);
  }
  fit(n, t, parent, pt, st);
  reg(st, n, t);
  return n;
}
// ---- measure: where each tree box really became a layer. prep() gives every tree node an id, its parent's id and its place relative to the root;
// reg() remembers (layer, tree node) while lib.js builds, also inside placed widgets; measure() compares them at the end.
let SEQ = 0;
function prep(t, p) {
  t._id = ++SEQ; t._pid = p ? p._id : 0; t._ax = p ? p._ax + num(t.x) : 0; t._ay = p ? p._ay + num(t.y) : 0;
  for (const c of t.c || []) prep(c, t);
}
function reg(st, n, t) { if (st.root && t && t._id && !t.spacer) (st.meas = st.meas || []).push({ n, t, root: st.root }); }
const r1 = (x) => Math.round(x * 10) / 10;
function measure(st) {
  const es = st.meas || [], byId = new Map(es.map((e) => [e.t._id, e]));
  let checked = 0;
  for (const e of es) {
    const b = e.n.absoluteBoundingBox, o = e.root.absoluteBoundingBox, t = e.t;
    if (!b || !o || !Number.isFinite(t.w_) || !Number.isFinite(t.h)) continue;
    checked++;
    const g = { x: b.x - o.x, y: b.y - o.y, w: b.width, h: b.height };
    e.g = g; e.pos = Math.abs(g.x - t._ax) > 2 || Math.abs(g.y - t._ay) > 2;
    if (t.t === 'text' && e.n.characters !== t.text.s) { e.other = true; checked--; continue; } // a layer bound to a text property shows the property's default: not this tree's text
    if (t.t === 'text') { // position and number of lines, not the width
      const k = t.text && t.text.lines;
      e.gl = k > 0 && t.h > 0 ? Math.round(g.h / (t.h / k)) : k;
      e.bad = e.pos || e.gl !== k;
    } else e.bad = e.pos || Math.abs(g.w - t.w_) > 2 || Math.abs(g.h - t.h) > 2;
  }
  const path = (e) => { const p = []; for (let x = e; x; x = byId.get(x.t._pid)) p.unshift(x.t.comp || x.t.w || x.t.t); return p.join('/'); };
  // a box that holds such a text takes its size from the default text: counted as explained, not as off
  const tainted = new Set();
  for (const e of es) if (e.other) for (let x = byId.get(e.t._pid); x; x = byId.get(x.t._pid)) tainted.add(x);
  // Figma shows an empty slot 100 px high whatever the sample was: the boxes that hold one are explained too
  for (const sl of st.emptySlots || []) for (let x = byId.get(sl._pid); x; x = byId.get(x.t._pid)) tainted.add(x);
  let explained = 0;
  for (const e of es) if (e.bad && tainted.has(e)) { e.bad = false; explained++; }
  const bad = es.filter((e) => e.bad), first = [];
  for (const e of bad) {
    const par = byId.get(e.t._pid);
    if (par && par.bad || first.length >= 8) continue;
    const t = e.t, g = e.g, name = t.t === 'text' ? 'Text "' + String(t.text.s).slice(0, 20) + '"' : t.comp || t.w || t.t;
    first.push(`${name} ${r1(t.w_)}x${r1(t.h)}${t.t === 'text' ? ' (' + t.text.lines + ' lines)' : ''} is ${r1(g.w)}x${r1(g.h)}${t.t === 'text' ? ' (' + e.gl + ' lines)' : ''}${e.pos ? ' at ' + r1(g.x) + ',' + r1(g.y) + ' not ' + r1(t._ax) + ',' + r1(t._ay) : ''} in ${path(e)}`);
  }
  delete st.meas; delete st.root; delete st.emptySlots;
  return { checked, off: bad.length, explained, first };
}
const newStats = () => ({ nodes: 0, instances: 0, unlinked: 0, boundPaints: 0, rawPaints: 0, refused: [], removed: [], missingSlots: [], nestedMismatch: [], approxJustify: 0, overrides: 0, missingIcons: [], missingImages: 0, fontFailed: [] });
const clear = (n) => { for (const c of [...n.children]) c.remove(); };
// A rebuilt component keeps its slot nodes: each createSlot adds a SLOT property, and re-runs would pile them up.
// A bare slot stacks nothing: its content would pile up at 0,0. It lays out like the parent it sits in.
function shapeSlot(sl, parent, st, t) {
  try { sl.minHeight = null; } catch (e) { /* a new slot has none */ } // a kept slot from an older draw may still carry the old 48 px minimum
  sl.fills = []; // a new slot is white
  const row = parent.layoutMode === 'HORIZONTAL';
  sl.layoutMode = row ? 'HORIZONTAL' : 'VERTICAL';
  // in a row an empty slot takes no room (an icon or a badge goes in); in a column it is as wide as the card
  // a parent without auto layout places the slot by x,y: there is nothing to size against
  if (!parent.layoutMode || parent.layoutMode === 'NONE') { if (t && t.w_ > 0 && t.h > 0) { sl.x = t.x || 0; sl.y = t.y || 0; sl.resize(t.w_, t.h); } } // no auto layout: the slot has the box the tree gave it
  else try { sl.layoutSizingHorizontal = row ? 'HUG' : 'FILL'; sl.layoutSizingVertical = 'HUG'; } catch (e) { refuse(st, 'slot sizing', t, e); }
}
function takeSlot(opts, f) {
  const label = slotLabel(opts.fields, f), sl = opts.keep.get(label) || opts.keep.get(f) || opts.comp.createSlot();
  opts.keep.delete(label); opts.keep.delete(f); sl.name = label;
  return sl;
}

// An empty slot in a column is 32 high and the card round it hugs: it grows with what is dropped in and shrinks when it goes.
// (a slot with its sample, or in a row, keeps what it has)
function emptySlotsHug(c, st, t) {
  if (c.height < 56) return; // a fixed box smaller than the minimum (Field, 40) cannot hold it: it must not grow
  for (const sl of c.findAll((n) => n.type === 'SLOT' && n.visible !== false && n.children.length === 0 && n.layoutMode === 'VERTICAL')) {
    try { sl.minHeight = 32; } catch (e) { refuse(st, 'slot minHeight', t, e); } // an instance cannot override a slot's minimum: 32 fits the smallest card (38 high)
    const chain = [];
    for (let p = sl.parent; p; p = p.parent) { chain.unshift(p); if (p.id === c.id) break; }
    for (const a of chain) {
      if (!a.layoutMode || a.layoutMode === 'NONE') continue;
      try { a.layoutSizingVertical = 'HUG'; } catch (e) { refuse(st, 'HUG (round an empty slot)', t, e); }
    }
  }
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
    // a variant of a set is named Property=Value, or Figma refuses setProperties on every instance ("Main component does not have valid existing property values")
    c.name = single && (!owner || owner.type === 'COMPONENT') ? name : single && !/=/.test(v.name) ? 'Version=Default' : v.name;
    applyStyle(c, v.tree, ctx, st); size(c, v.tree);
    prep(v.tree, null); st.root = c; reg(st, c, v.tree);
    const opts = { main: def.cls, comp: c, slots: new Set(), passed: new Set(), texts: [], keep, fields: def.slots || [] };
    // a component whose root is itself a text, icon or image: the root is drawn as the one child
    const kids = v.tree.t === 'frame' ? v.tree.c || [] : [{ ...v.tree, comp: undefined, sig: undefined, x: 0, y: 0 }];
    for (const ch of kids) await build(ch, c, ctx, st, opts, v.tree);
    // a one-picture main has no layout: its picture follows the instance's size (Bar: wider placements, a wider bar)
    if (v.tree.t === 'image') for (const r of c.children) if (r.type === 'RECTANGLE') try { r.constraints = { horizontal: 'STRETCH', vertical: 'STRETCH' }; } catch (e) { refuse(st, 'STRETCH', v.tree, e); }
    // a wrapper (one nested instance, same size) must resize with its child
    const only = c.children.filter((k) => k.type !== 'SLOT');
    if (only.length === 1 && only[0].type === 'INSTANCE' && (v.tree.c || []).length === 1 && v.tree.c[0].comp && sameSize(v.tree.c[0], v.tree)) {
      const k = only[0];
      if (c.layoutMode && c.layoutMode !== 'NONE') { k.layoutSizingHorizontal = 'FILL'; k.layoutSizingVertical = 'FILL'; }
      else { // as wide as its card
        c.layoutMode = 'VERTICAL'; c.itemSpacing = 0; c.paddingTop = c.paddingRight = c.paddingBottom = c.paddingLeft = 0;
        // the wrapper keeps the app's size unless the tree says hug (hugIt below); its child fills it, or hugs where the wrapper hugs height
        c.primaryAxisSizingMode = 'FIXED'; c.counterAxisSizingMode = 'FIXED';
        k.layoutSizingHorizontal = 'FILL';
        k.layoutSizingVertical = /h/.test(v.tree.hug || '') ? 'HUG' : 'FILL';
      }
    }
    hugIt(c, v.tree, st); // after the wrapper step: a wrapper gets its auto layout there, and HUG needs one
    // a slot this variant does not use is hidden (an empty slot keeps a 100 px placeholder); the variant name says so (leading=no)
    for (const f of def.slots || []) if (!opts.slots.has(f) && !opts.passed.has(f)) { opts.slots.add(f); const sl = takeSlot(opts, f); c.appendChild(sl); shapeSlot(sl, c, st, { w: def.cls + ' (unused slot)' }); sl.visible = false; }
    emptySlotsHug(c, st, v.tree);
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
  // the layer list shows the label ("Admin: roster"), never the file name; the section is found by either, so its id stays
  let sec = secBy(page, def.section, def.label);
  if (!sec) sec = figma.createSection();
  sec.name = def.label || def.section;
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
  st.measure = measure(st);
  return { id: owner.id, variantIds: comps.map((c) => c.id), stats: st };
}

// Our frame: a direct child of OUR section with this annotation that still stands (1 px) where the script put it last (the 'at:' annotation;
// without one, where it is planned). A moved frame, a copy elsewhere, another section or page is never touched.
function pickFrame(cands, a, sec) {
  const num = (n) => String(n.id).split(/[:;]/).map(Number);
  const low = (p, q) => { const x = num(p), y = num(q); for (let i = 0; i < Math.max(x.length, y.length); i++) { const d = (x[i] || 0) - (y[i] || 0); if (d) return d; } return 0; };
  const stands = (n) => {
    if (n.type !== 'FRAME' || n.parent !== sec || !(n.annotations || []).some((x) => x.label === a.id)) return false;
    const at = (n.annotations || []).map((x) => /^at: (-?[\d.]+),(-?[\d.]+)$/.exec(x.label)).find(Boolean);
    const [px, py] = at ? [+at[1], +at[2]] : [a.x, a.y];
    return Math.abs(n.x - px) <= 1 && Math.abs(n.y - py) <= 1;
  };
  return cands.filter(stands).sort(low)[0];
}
async function placeScreen(a, sectionName, pagePrefix = '03') {
  const ctx = await getCtx(), page = pageByPrefix(pagePrefix);
  await figma.setCurrentPageAsync(page);
  await sigIndex(ctx);
  await figma.setCurrentPageAsync(page);
  let sec = page.children.find((n) => n.type === 'SECTION' && n.name === sectionName);
  if (!sec) { sec = figma.createSection(); sec.name = sectionName; page.appendChild(sec); }
  sec.fills = [paintFor({ v: 'Colour/surface' }, ctx).paint]; // light, so the texts and the frames read
  const cands = sec.children;
  a = { ...a, id: a.id || `id: ${a.screen} · state: ${a.state} · device: ${a.device}`, x: a.x || 0, y: a.y || 0 };
  let fr = pickFrame(cands, a, sec);
  const st = newStats();
  if (fr) clear(fr); // only our own frame that stands where we put it is redrawn; the plan may move it
  else { fr = figma.createFrame(); sec.appendChild(fr); }
  fr.x = a.x; fr.y = a.y;
  fr.name = a.title || `${a.screen} / ${a.state} / ${a.device}`;
  fr.annotations = [{ label: a.id }, { label: `at: ${a.x},${a.y}` }];
  applyStyle(fr, a.tree, ctx, st); size(fr, a.tree);
  prep(a.tree, null); st.root = fr; reg(st, fr, a.tree);
  ctx.inScreen = true;
  try { for (const c of a.tree.c || []) await build(c, fr, ctx, st, null, a.tree); } finally { ctx.inScreen = false; }
  // the frame is the app's size, fixed and clipped, whatever its content asked for
  if (fr.layoutMode && fr.layoutMode !== 'NONE') { fr.primaryAxisSizingMode = 'FIXED'; fr.counterAxisSizingMode = 'FIXED'; }
  fr.resize(a.tree.w_, a.tree.h); fr.clipsContent = true;
  st.frameId = fr.id;
  st.measure = measure(st);
  return st;
}

// Header and column labels of a section on page 03, plain text layers named '· …', redrawn on every run; the section takes its size and y.
// a = {page, section, y, w, h, items:[{name, x, y, w, lines:[{style, s}]}]}
async function placeTexts(a) {
  const ctx = await getCtx(), page = pageByPrefix(a.page || '03');
  await figma.setCurrentPageAsync(page);
  let sec = secBy(page, a.section);
  const fresh = !sec;
  if (!sec) { sec = figma.createSection(); sec.name = a.section; page.appendChild(sec); }
  sec.fills = [paintFor({ v: 'Colour/surface' }, ctx).paint];
  for (const c of [...sec.children]) if (c.type === 'TEXT' && c.name.startsWith('· ')) c.remove();
  for (const it of a.items) {
    let y = it.y;
    for (const [i, l] of it.lines.entries()) {
      const n = await mkLabel(sec, l.s, l.style, l.style === 'Type/title' ? 'Colour/text' : 'Colour/textMuted', ctx, it.w);
      n.name = i ? `${it.name} ${i + 1}` : it.name; n.x = it.x; n.y = y; y += n.height + 8;
    }
  }
  if (fresh) { sec.x = 0; sec.y = a.y; } // a partial run (--screens, --only) plans from y 0: an existing section keeps its place
  const kids = sec.children, right = kids.reduce((m, c) => Math.max(m, c.x + c.width), 0), low = kids.reduce((m, c) => Math.max(m, c.y + c.height), 0);
  sec.resizeWithoutConstraints(Math.max(a.w, right + MARGIN), Math.max(a.h, low + MARGIN)); // never smaller than its content plus the margin
  return { section: sec.id };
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
// Versions in a set: one in each row when wider than 300, small ones side by side. The set is resized first (without constraints, so
// nothing is dragged along), then every version gets its place.
function gridVariants(set, maxW = 1100, gap = 24, pad = 24, small = 300) {
  let x = pad, y = pad, rowH = 0, right = 0, lone = false;
  const at = [];
  for (const v of set.children) {
    const big = v.width > small;
    if (x > pad && (big || lone || x + v.width > maxW)) { x = pad; y += rowH + gap; rowH = 0; }
    lone = big;
    at.push([v, x, y]); x += v.width + gap; rowH = Math.max(rowH, v.height); right = Math.max(right, x - gap);
  }
  set.resizeWithoutConstraints(right + pad, y + rowH + pad);
  for (const [v, vx, vy] of at) { v.x = vx; v.y = vy; }
}
// a = {section, label?, intro, items:[{cls, doc, example?: tree}]}. Helper nodes ('· ', 'Example: ') are redrawn, components stay.
async function arrange(a) {
  const ctx = await getCtx();
  await sigIndex(ctx);
  const page = pageByPrefix('02');
  await figma.setCurrentPageAsync(page);
  const sec = secBy(page, a.section, a.label), st = newStats(), missing = [];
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
    if (it.example) { prep(it.example, null); ex = await build(it.example, sec, ctx, st, null, null); ex.name = 'Example: ' + it.cls; }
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
  sec.name = a.label || a.section;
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
    const sec = secBy(page, nm);
    if (!sec) { out.push(nm + ': missing'); continue; }
    sec.x = 0; sec.y = y; y += sec.height + 200; out.push(sec.id);
  }
  return out;
}
// The rectangles upload_assets leaves on the page: top-level nodes carrying one of these image hashes.
async function removeCarriers(hashes, prefix = '02') {
  const page = pageByPrefix(prefix);
  await figma.setCurrentPageAsync(page);
  const gone = page.children.filter((n) => n.type !== 'SECTION' && Array.isArray(n.fills) && n.fills.some((f) => f.type === 'IMAGE' && hashes.includes(f.imageHash)));
  gone.forEach((n) => n.remove());
  return gone.length;
}

// no name: every section of both pages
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
    for (const sec of page.children.filter((n) => n.type === 'SECTION' && (!sectionName || n.name === sectionName))) {
      for (const c of sec.children) {
        await visit(c);
        if (p === '03' && c.type === 'FRAME') {
          const l = (c.annotations || []).map((x) => x.label).find((x) => x.startsWith('id: '));
          if (!l) r.missingIds++; else if (seen.has(l)) r.duplicateIds++; else seen.add(l);
        }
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
  else if (d.kind === 'calls') for (const c of d.data.calls) out.push(await PB[c.fn](...c.args)); // several calls, one carrier
  else throw new Error('unknown kind ' + d.kind);
  return out;
}

// A frame shows another colour mode (Light / Dark) of every collection that has it: for checking, and what the owner does by hand.
async function setMode(ids, name) {
  const cols = await figma.variables.getLocalVariableCollectionsAsync(), done = [];
  for (const id of ids) {
    const n = await figma.getNodeByIdAsync(id);
    for (const c of cols) { const m = c.modes.find((x) => x.name.toLowerCase() === name.toLowerCase()); if (m) n.setExplicitVariableModeForCollection(c, m.modeId); }
    done.push(id);
  }
  return done;
}
const PB = { setMode, arrange, stack, removeCarriers, setImages: async (m) => { (await getCtx()).images = m; }, context, upsertComponent, placeScreen, placeTexts, lint, propagationSelfTest, run, pure: { fit0, wrapsInColumn, inferExpanded, gridVariants, layoutProps, paintFor, isDefaultName, gradientPaint, pickFrame, sharesRow, offsetKids, cellRow, startPad, inferCross, fixLayout } };
return data && data.kind ? PB.run(data) : PB;

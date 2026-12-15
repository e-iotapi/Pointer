// Shared helpers for the page 01 section scripts. Paste before one sections_<name>.js body. Idempotent: a section frame is rebuilt in place (same y).
const P = figma.root.children.find((p) => p.id === '1:2'); await figma.setCurrentPageAsync(P);
const cols = await figma.variables.getLocalVariableCollectionsAsync();
const vars = await figma.variables.getLocalVariablesAsync();
const V = (n) => { const v = vars.find((x) => x.name === n); if (!v) throw new Error('no var ' + n); return v; };
const CO = cols.find((c) => c.name === 'Colour');
const styles = await figma.getLocalTextStylesAsync();
const TS = (n) => styles.find((s) => s.name === 'Type/' + n);
for (const s of ['Regular', 'Medium', 'SemiBold', 'Bold']) await figma.loadFontAsync({ family: 'Montserrat', style: s });
const fillV = (n) => [figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', V(n))];
const strokeV = (node, n, w = 1) => { node.strokes = fillV(n); node.strokeWeight = w; };
const radius = (node, n) => ['topLeftRadius', 'topRightRadius', 'bottomLeftRadius', 'bottomRightRadius'].forEach((c) => node.setBoundVariable(c, V(n)));
function box(parent, name, o = {}) {
  const f = figma.createAutoLayout(o.dir || 'VERTICAL'); f.name = name; parent.appendChild(f);
  f.itemSpacing = o.gap ?? 0; const p = o.pad ?? 0; f.paddingTop = f.paddingBottom = f.paddingLeft = f.paddingRight = p;
  f.fills = o.fill ? fillV(o.fill) : [];
  if (o.fillW) f.layoutSizingHorizontal = 'FILL';
  if (o.align) f.counterAxisAlignItems = o.align;
  return f;
}
async function txt(parent, s, style, colour = 'Colour/text', o = {}) {
  const t = figma.createText(); parent.appendChild(t);
  t.fontName = { family: 'Montserrat', style: 'Regular' }; t.characters = s; t.name = o.name || s;
  await t.setTextStyleIdAsync(TS(style).id); t.fills = fillV(colour);
  if (o.fill) { t.textAutoResize = 'HEIGHT'; t.layoutSizingHorizontal = 'FILL'; }
  return t;
}
function panel(parent, name, modeName) {
  const p = box(parent, name, { gap: 20, pad: 24, fill: 'Colour/background', fillW: true });
  radius(p, 'Radii/card'); strokeV(p, 'Colour/outline');
  if (modeName) p.setExplicitVariableModeForCollection(CO, CO.modes.find((m) => m.name === modeName).modeId);
  return p;
}
function wrap(parent, name, gap = 12) {
  const g = box(parent, name, { dir: 'HORIZONTAL', gap, fillW: true }); g.layoutWrap = 'WRAP'; g.counterAxisSpacing = gap; return g;
}
async function section(name, build) {
  const full = 'Foundations / ' + name; let y = null;
  const old = P.children.find((c) => c.name === full); if (old) { y = old.y; old.remove(); }
  const s = figma.createAutoLayout('VERTICAL'); s.name = full; P.appendChild(s);
  s.itemSpacing = 32; s.paddingTop = s.paddingBottom = s.paddingLeft = s.paddingRight = 48;
  s.resize(2000, 100); s.layoutSizingHorizontal = 'FIXED'; s.layoutSizingVertical = 'HUG';
  s.fills = fillV('Colour/background'); s.x = 0;
  s.y = y ?? (P.children.filter((c) => c !== s).reduce((m, c) => Math.max(m, c.y + c.height), -120) + 120);
  await txt(s, name, 'display', 'Colour/text', { name: 'Title' });
  await build(s);
  return { id: s.id, w: s.width, h: s.height, y: s.y };
}
async function swatch(parent, label, fillName, w = 132) {
  const c = box(parent, 'Swatch ' + label, { gap: 6 }); c.resize(w, 10); c.layoutSizingHorizontal = 'FIXED'; c.layoutSizingVertical = 'HUG';
  const r = figma.createRectangle(); r.name = 'Chip ' + label; c.appendChild(r); r.resize(w, 56); r.layoutSizingHorizontal = 'FILL';
  r.fills = fillV(fillName); radius(r, 'Radii/chip'); strokeV(r, 'Colour/outline');
  await txt(c, label, 'caption', 'Colour/text', { fill: true, name: 'Label ' + label });
  return c;
}

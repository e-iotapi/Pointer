// Lays page 03 out: one section per screen; phone, tablet and desktop each on their own rows; a name and a plain sentence for every state.
// Run after the screens are drawn; run_screens.mjs writes it as layout_screens.js with AREAS filled in (run_screens.mjs, design/states.toml). Safe to run again.
// AREAS = [{section, title, purpose, states: [[name, label, note], ...]}]. Frames are found by their hidden 'id' tag, never by place.
const AREAS = __AREAS__;
const page = figma.root.children.find((p) => p.name.startsWith('03'));
await figma.setCurrentPageAsync(page);
for (const s of ['Bold', 'Medium']) await figma.loadFontAsync({ family: 'Montserrat', style: s });
const vars = await figma.variables.getLocalVariablesAsync('COLOR');
const V = (n) => { const v = vars.find((x) => x.name === n); if (!v) throw new Error('no colour ' + n); return v; };
const fill = (n) => [figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', V(n))];
const M = 96, GAP = 80, INNER = 4 * 1440 + 3 * GAP, W = INNER + 2 * M;
const ROWS = [['Phone', 390, 12], ['Tablet', 768, 7], ['Desktop', 1440, 4]]; // device, width, how many fit in a row
function text(sec, s, size, lh, style, colour, x, y, w) {
  const n = figma.createText(); sec.appendChild(n);
  n.fontName = { family: 'Montserrat', style }; n.characters = s; n.fontSize = size; n.lineHeight = { unit: 'PIXELS', value: lh };
  n.fills = fill(colour); n.textAutoResize = 'HEIGHT'; n.resize(w, lh); n.name = '· ' + s.slice(0, 30); n.x = x; n.y = y; return n;
}
let Y = 0; const order = [], missing = [], extra = [];
for (const { section, title, purpose, states } of AREAS) {
  const sec = page.children.find((n) => n.type === 'SECTION' && n.name === section);
  if (!sec) { missing.push(section); continue; }
  for (const c of [...sec.children]) if (c.type === 'TEXT' && c.name.startsWith('· ')) c.remove();
  const frames = {};
  for (const f of sec.children) {
    const m = /state: (\w+) · device: (\w+)/.exec(f.getSharedPluginData('pointer', 'id')), k = m && m[2] + '/' + m[1];
    // only a frame that stands where a script put it is ours; a copy or a moved one is the owner's and stays
    if (!m || frames[k] || f.getSharedPluginData('pointer', 'at') !== `${f.x},${f.y}`) extra.push(f.name); else frames[k] = f;
  }
  sec.resizeWithoutConstraints(W, 30000);
  text(sec, title, 140, 168, 'Bold', 'Colour/text', M, 80, INNER);
  text(sec, purpose, 44, 56, 'Medium', 'Colour/textMuted', M, 256, INNER);
  let y = 432;
  for (const [dev, wide, per] of ROWS) {
    text(sec, `${dev}, ${wide} wide`, 72, 88, 'Bold', 'Colour/text', M, y, INNER); y += 136;
    const block = dev === 'Phone' ? 208 : 52; // room for the labels: two lines and a sentence on phones, one line on the others
    for (let i = 0; i < states.length; i += per) {
      let low = y;
      states.slice(i, i + per).forEach(([st, label, note], k) => {
        const f = frames[dev + '/' + st]; if (!f) { missing.push(`${title} / ${label} / ${dev}`); return; }
        const x = M + k * (wide + GAP), l = text(sec, label, 44, 52, 'Bold', 'Colour/text', x, y, wide);
        if (dev === 'Phone') text(sec, note, 24, 32, 'Medium', 'Colour/textMuted', x, y + l.height + 8, wide);
        f.x = x; f.y = y + block + 56; f.setSharedPluginData('pointer', 'at', `${f.x},${f.y}`);
        low = Math.max(low, f.y + f.height);
      });
      y = low + 96;
    }
    y += 64;
  }
  const low = sec.children.reduce((m, c) => Math.max(m, c.y + c.height), 0), right = sec.children.reduce((m, c) => Math.max(m, c.x + c.width), 0);
  sec.resizeWithoutConstraints(Math.max(W, right + M), Math.max(y - 64, low + M)); sec.x = 0; sec.y = Y; Y += sec.height + 300;
  order.push(sec);
}
for (const s of order.slice().reverse()) page.appendChild(s); // the layer list reads top to bottom like the page
page.backgrounds = [{ type: 'SOLID', color: { r: 0.88, g: 0.88, b: 0.86 } }]; // light, so Figma writes frame names dark
return { mutatedNodeIds: order.map((s) => s.id), missing, extra, height: Y };

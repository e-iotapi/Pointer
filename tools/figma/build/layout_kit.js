// Lays page 02 out: three titled groups, widgets packed in columns, a plain sentence under each name.
// Run after the kit is drawn; run_kit.mjs writes it as layout_kit.js with NOTES filled in (design/widget_notes.json). Safe to run again.
const NOTES = __NOTES__;
const page = figma.root.children.find((p) => p.name.startsWith('02'));
await figma.setCurrentPageAsync(page);
for (const s of ['Bold', 'Medium']) await figma.loadFontAsync({ family: 'Montserrat', style: s });
const vars = await figma.variables.getLocalVariablesAsync('COLOR');
const V = (n) => { const v = vars.find((x) => x.name === n); if (!v) throw new Error('no colour ' + n); return v; };
const fill = (n) => [figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', V(n))];
const isOwner = (n) => n.type === 'COMPONENT' || n.type === 'COMPONENT_SET';
const UNIT = 700, GUT = 100, UNITS = 8, PAD = 50, GAPX = 60, GAPY = 80, HEAD = 340;
const span = (k) => k * UNIT + (k - 1) * GUT;
function text(parent, s, size, lh, style, colour, x, y, w) {
  const n = figma.createText(); parent.appendChild(n);
  n.fontName = { family: 'Montserrat', style }; n.characters = s; n.fontSize = size; n.lineHeight = { unit: 'PIXELS', value: lh };
  n.fills = fill(colour); n.textAutoResize = 'HEIGHT'; n.resize(w, lh); n.name = '· ' + s.slice(0, 30); n.x = x; n.y = y; return n;
}
// versions of one widget: one column while that stays short, else side by side
function grid(set, maxW) {
  const pad = 24, gap = 24, vs = set.children;
  const oneCol = vs.every((v) => v.width > 300) && vs.reduce((s, v) => s + v.height + gap, 0) <= 560;
  let x = pad, y = pad, rowH = 0, right = 0; const at = [];
  for (const v of vs) {
    if (x > pad && (oneCol || x + v.width + pad > maxW)) { x = pad; y += rowH + gap; rowH = 0; }
    at.push([v, x, y]); x += v.width + gap; rowH = Math.max(rowH, v.height); right = Math.max(right, x - gap);
  }
  set.resizeWithoutConstraints(right + pad, y + rowH + pad);
  for (const [v, vx, vy] of at) { v.x = vx; v.y = vy; }
}
const ONE = /^(Marks|Stats|Calendar|Reviews|Resources|More|Offshoot)/, ADMIN = /^Admin/;
const GROUPS = [
  ['Shared widgets', 'Used on many screens, so look here first. Drag a widget into your screen. An “Example” beside it is only there to look at.', (n) => !ONE.test(n) && !ADMIN.test(n)],
  ['Made for one screen', 'Parts that belong to a single screen, such as Stats or Reviews.', (n) => ONE.test(n)],
  ['Admin widgets', 'Parts of the Controls pages. Students never see these.', (n) => ADMIN.test(n)],
];
for (const c of [...page.children]) if (c.type === 'FRAME' && c.name.startsWith('· ')) c.remove();
const keys = Object.keys(NOTES), rank = (test) => { const i = keys.findIndex(test); return i < 0 ? keys.length : i; }; // the notes file gives the order
const secs = page.children.filter((n) => n.type === 'SECTION').sort((a, b) => rank((k) => k.startsWith(a.name + '/')) - rank((k) => k.startsWith(b.name + '/')));
const order = [], noNote = []; let Y = 0, widgets = 0;
for (const [title, line, pick] of GROUPS) {
  const head = figma.createFrame(); head.name = '· ' + title; page.appendChild(head); head.resize(span(UNITS), HEAD); head.x = 0; head.y = Y;
  head.fills = fill('Colour/surface'); head.cornerRadius = 24;
  text(head, title, 140, 168, 'Bold', 'Colour/text', 80, 56, span(UNITS) - 160); text(head, line, 44, 56, 'Medium', 'Colour/textMuted', 80, 236, span(UNITS) - 160);
  order.push(head);
  const sky = Array(UNITS).fill(Y + HEAD + GUT);
  for (const sec of secs.filter((s) => pick(s.name))) {
    sec.children.filter((c) => c.type === 'TEXT' && c.name.startsWith('· ')).forEach((x) => x.remove());
    const wideSec = sec.name === 'Templates' ? 3 : 2, full = span(wideSec) - 2 * PAD;
    const place = (o) => rank((k) => k === sec.name + '/' + o.name.split('/').pop());
    const blocks = sec.children.filter(isOwner).sort((a, b) => place(a) - place(b)).map((o) => {
      const cls = o.name.split('/').pop(), note = NOTES[sec.name + '/' + cls], ex = sec.children.find((c) => c.name === 'Example: ' + cls);
      if (!note) noNote.push(sec.name + '/' + cls);
      if (o.type === 'COMPONENT_SET') grid(o, full);
      const beside = ex && o.width + GAPX + ex.width <= full;
      return { o, cls, note, ex, beside, cw: !ex ? o.width : beside ? o.width + GAPX + ex.width : Math.max(o.width, ex.width), h: !ex ? o.height : beside ? Math.max(o.height, ex.height) : o.height + ex.height + 60 };
    });
    widgets += blocks.length;
    const u = blocks.every((b) => b.cw <= UNIT - 2 * PAD) && blocks.reduce((s, b) => s + 120 + GAPY + b.h, 0) <= 1300 ? 1 : wideSec;
    const inner = span(u) - 2 * PAD, cols = u === 1 ? 1 : 2, colW = cols === 1 ? inner : (inner - GAPX) / 2;
    sec.resizeWithoutConstraints(span(u), 20000);
    // a template is an empty page: it needs a ground it stands out from. A section draws the paint's own colour, not the variable's: give it both
    const ground = V(sec.name === 'Templates' ? 'Colour/surface' : 'Colour/background'), { r, g, b: blue } = ground.resolveForConsumer(sec).value;
    sec.fills = [figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r, g, b: blue } }, 'color', ground)];
    const name = sec.name.replace(/^Admin: /, ''), top = text(sec, name[0].toUpperCase() + name.slice(1), 56, 68, 'Bold', 'Colour/text', PAD, 40, inner);
    const h = Array(cols).fill(40 + top.height + 40);
    for (const b of blocks) {
      const wide = b.cw > colW, c = !wide && cols > 1 && h[1] < h[0] ? 1 : 0, x = PAD + c * (colW + GAPX), w = wide ? inner : colW;
      let y = wide ? Math.max(...h) : h[c];
      y += text(sec, b.cls, 28, 36, 'Bold', 'Colour/text', x, y, w).height + 4;
      if (b.note) y += text(sec, b.note, 20, 28, 'Medium', 'Colour/textMuted', x, y, Math.min(w, 700)).height;
      y += 16;
      const cap = b.ex ? 30 : 0;
      b.o.x = x; b.o.y = y + (b.beside ? cap : 0); let low = b.o.y + b.o.height;
      if (b.ex) {
        const ex = b.beside ? x + b.o.width + GAPX : x, ey = b.beside ? y + cap : low + 24 + cap;
        text(sec, 'Example', 18, 26, 'Bold', 'Colour/textMuted', ex, ey - cap, 200); b.ex.x = ex; b.ex.y = ey; low = Math.max(low, ey + b.ex.height);
      }
      if (wide) h.fill(low + GAPY); else h[c] = low + GAPY;
    }
    sec.resizeWithoutConstraints(span(u), Math.max(...h) - GAPY + PAD + 10);
    let best = 0, at = Infinity;
    for (let i = 0; i + u <= UNITS; i++) { const m = Math.max(...sky.slice(i, i + u)); if (m < at - 1) { at = m; best = i; } }
    sec.x = best * (UNIT + GUT); sec.y = at; sky.fill(at + sec.height + GUT, best, best + u);
    order.push(sec);
  }
  Y = Math.max(...sky) + 200;
}
for (const n of order.slice().reverse()) page.appendChild(n); // the layer list reads top to bottom like the page
page.backgrounds = [{ type: 'SOLID', color: { r: 0.88, g: 0.88, b: 0.86 } }]; // light, so Figma writes frame names dark
const overlaps = [];
for (const sec of order) for (const [i, a] of sec.children.entries()) for (const b of sec.children.slice(i + 1)) if (a.x < b.x + b.width - 1 && b.x < a.x + a.width - 1 && a.y < b.y + b.height - 1 && b.y < a.y + a.height - 1) overlaps.push([sec.name, a.name, b.name]);
return { mutatedNodeIds: order.map((n) => n.id), sections: order.length - GROUPS.length, widgets, noNote, overlaps, width: span(UNITS), height: Y };

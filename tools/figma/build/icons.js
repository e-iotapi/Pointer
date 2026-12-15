// Icon components on page 01 ("Foundations / Icons"). Paste sections_prelude.js first, then this file with ICONS = [[name, codepoint, svgPathData, [alsoNames]], ...] (alphabetical).
// Idempotent: a component is found by its last description line `sig:icon-<codepoint>`, and a re-run redraws it in place (same id).
const ICONS = __ICONS__;
const SEC = 'Foundations / Icons';
let s = P.children.find((c) => c.name === SEC);
let grid;
if (!s) {
  s = figma.createAutoLayout('VERTICAL'); s.name = SEC; P.appendChild(s);
  s.itemSpacing = 32; s.paddingTop = s.paddingBottom = s.paddingLeft = s.paddingRight = 48;
  s.resize(2000, 100); s.layoutSizingHorizontal = 'FIXED'; s.layoutSizingVertical = 'HUG'; s.fills = fillV('Colour/background'); s.x = 0;
  s.y = P.children.filter((c) => c !== s).reduce((m, c) => Math.max(m, c.y + c.height), -120) + 120;
  await txt(s, 'Icons', 'display', 'Colour/text', { name: 'Title' });
  await txt(s, 'Every icon the app draws, one component each: Icon/<name>, 24 by 24, colour from Colour/text. Drop one in from the Assets panel and recolour it with a Colour variable.', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const p = panel(s, 'Icons', null); grid = wrap(p, 'Icons grid', 24); grid.name = 'Icons grid';
} else grid = s.findOne((n) => n.name === 'Icons grid');
const have = {};
for (const c of grid.findAllWithCriteria({ types: ['COMPONENT'] })) { const m = /sig:icon-(\d+)$/.exec(c.description); if (m) have[m[1]] = c; }
const out = { created: [], updated: [], ids: {} };
for (const [name, cp, d, also] of ICONS) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="#000" d="${d}"/></svg>`;
  const f = figma.createNodeFromSvg(svg);
  let c = have[cp];
  if (!c) {
    c = figma.createComponentFromNode(f);
    const cell = box(grid, 'Cell ' + name, { gap: 8, align: 'CENTER' }); cell.resize(140, 10); cell.layoutSizingHorizontal = 'FIXED'; cell.layoutSizingVertical = 'HUG';
    cell.appendChild(c);
    await txt(cell, name, 'caption', 'Colour/text', { fill: true, name: 'Label ' + name }).then((t) => { t.textAlignHorizontal = 'CENTER'; });
    out.created.push(name);
  } else {
    for (const k of [...c.children]) k.remove();
    for (const k of [...f.children]) c.appendChild(k);
    f.remove(); out.updated.push(name);
    const cell = c.parent, lab = cell.findOne((n) => n.type === 'TEXT');
    cell.name = 'Cell ' + name; lab.name = 'Label ' + name; if (lab.characters !== name) lab.characters = name;
  }
  c.name = 'Icon/' + name; c.description = `Material icon ${name}.${also && also.length ? '\nalso: ' + also.join(', ') : ''}\nsig:icon-${cp}`;
  c.fills = []; c.clipsContent = true; c.resize(24, 24);
  for (const v of c.findAll((n) => 'fills' in n && n.type !== 'COMPONENT')) v.fills = fillV('Colour/text');
  out.ids[name] = c.id;
}
[...grid.children].sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0)).forEach((cell, i) => grid.insertChild(i, cell));
return { created: out.created.length, updated: out.updated.length, ids: out.ids, section: s.id, grid: grid.id };

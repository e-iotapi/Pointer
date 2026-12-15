const SV = (n) => { const v = V(n); return Object.values(v.valuesByMode)[0]; };
const r3 = await section('Type', async (s) => {
  await txt(s, 'Ten text styles (Type/<style>), Montserrat. Size and family are bound to the Style collection variables.', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const p = panel(s, 'Type styles', null);
  for (const k of ['display', 'title', 'sheetTitle', 'editorial', 'section', 'body', 'button', 'gradeChip', 'label', 'caption']) {
    const st = TS(k);
    const r = box(p, 'Type ' + k, { dir: 'HORIZONTAL', gap: 24, fillW: true, align: 'CENTER' });
    const l = await txt(r, `Type/${k}  ·  ${st.fontSize}px  ·  ${st.fontName.style}`, 'caption', 'Colour/textMuted', { name: 'Label ' + k });
    l.textAutoResize = 'HEIGHT'; l.resize(280, l.height); l.layoutSizingHorizontal = 'FIXED';
    await txt(r, 'Plan your CGPA with Pointer 0123456789', k, 'Colour/text', { fill: true, name: 'Sample ' + k });
  }
});
const r4 = await section('Spacing & sizes', async (s) => {
  await txt(s, 'Scale collection: Space/* are gaps and padding, Sizes/* are fixed widths and heights. Each bar or square is bound to its variable.', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const p = panel(s, 'Space', null);
  await txt(p, 'Space', 'sheetTitle', 'Colour/text', { name: 'Heading' });
  for (const n of vars.filter((v) => v.name.startsWith('Space/')).map((v) => v.name)) {
    const r = box(p, n, { dir: 'HORIZONTAL', gap: 16, align: 'CENTER' });
    const l = await txt(r, `${n}  ·  ${SV(n)}`, 'caption', 'Colour/text', { name: 'Label ' + n }); l.textAutoResize = 'HEIGHT'; l.resize(180, l.height); l.layoutSizingHorizontal = 'FIXED';
    const b = figma.createRectangle(); b.name = 'Bar ' + n; r.appendChild(b); b.resize(SV(n), 16); b.fills = fillV('Colour/accent'); b.setBoundVariable('width', V(n));
  }
  const q = panel(s, 'Sizes', null);
  await txt(q, 'Sizes', 'sheetTitle', 'Colour/text', { name: 'Heading' });
  const g = wrap(q, 'Sizes row', 24); g.counterAxisAlignItems = 'MAX';
  for (const n of vars.filter((v) => v.name.startsWith('Sizes/')).map((v) => v.name)) {
    const c = box(g, n, { gap: 8, align: 'CENTER' }); c.counterAxisAlignItems = 'MIN';
    const b = figma.createRectangle(); b.name = 'Square ' + n; c.appendChild(b); b.resize(SV(n), SV(n)); b.fills = fillV('Colour/hero'); strokeV(b, 'Colour/border');
    b.setBoundVariable('width', V(n)); b.setBoundVariable('height', V(n));
    await txt(c, `${n.slice(6)}  ·  ${SV(n)}`, 'caption', 'Colour/text', { name: 'Label ' + n });
  }
});
const r5 = await section('Radii', async (s) => {
  await txt(s, 'Style collection (Standard): Radii/*. Each square has its corners bound to the variable.', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const p = panel(s, 'Radii', null);
  const g = wrap(p, 'Radii row', 24);
  for (const n of vars.filter((v) => v.name.startsWith('Radii/')).map((v) => v.name)) {
    const c = box(g, n, { gap: 8, align: 'CENTER' });
    const b = figma.createRectangle(); b.name = 'Square ' + n; c.appendChild(b); b.resize(110, 110); b.fills = fillV('Colour/hero'); strokeV(b, 'Colour/border', 2); radius(b, n);
    await txt(c, `${n}  ·  ${SV(n)}`, 'caption', 'Colour/text', { name: 'Label ' + n });
  }
});
return { r3, r4, r5 };

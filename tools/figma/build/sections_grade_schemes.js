const grades = ['A', 'A-', 'B', 'B-', 'C', 'C-', 'D', 'E', 'NC', 'blank'];
const r1 = await section('Grade tones & medals', async (s) => {
  await txt(s, 'Grade chips (Grade/<grade>/fill and /text) switch with the Colour mode. Medals are the same in light and dark.', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const row = box(s, 'Panels', { dir: 'HORIZONTAL', gap: 32, fillW: true });
  for (const m of ['Light', 'Dark']) {
    const p = panel(row, 'Grade tones / ' + m, m);
    await txt(p, m + ' mode', 'sheetTitle', 'Colour/text', { name: 'Heading' });
    const g = wrap(p, 'Chips', 16);
    for (const gr of grades) {
      const c = box(g, 'Grade ' + gr, { gap: 6, align: 'CENTER' });
      const chip = box(c, 'Chip ' + gr, { pad: 0, fill: 'Grade/' + gr + '/fill', align: 'CENTER' });
      chip.primaryAxisAlignItems = 'CENTER'; chip.resize(64, 34); chip.layoutSizingHorizontal = 'FIXED'; chip.layoutSizingVertical = 'FIXED'; radius(chip, 'Radii/badge');
      await txt(chip, gr === 'blank' ? '–' : gr, 'gradeChip', 'Grade/' + gr + '/text', { name: 'Grade text ' + gr });
      await txt(c, 'Grade/' + gr, 'caption', 'Colour/text', { name: 'Label ' + gr });
    }
  }
  const mp = panel(s, 'Medals', null);
  await txt(mp, 'Medals (Medal/<place>/stop1, stop2, stop3, ink)', 'sheetTitle', 'Colour/text', { name: 'Heading' });
  const mg = wrap(mp, 'Medals row', 20);
  for (const n of ['page1', 'page2', 'page3', 'page4', 'page5', 'card1', 'card2', 'card3', 'card4', 'card5']) {
    const c = box(mg, 'Medal ' + n, { gap: 6, align: 'CENTER' });
    const d = box(c, 'Disc ' + n, { align: 'CENTER' }); d.primaryAxisAlignItems = 'CENTER'; d.resize(64, 64); d.layoutSizingHorizontal = 'FIXED'; d.layoutSizingVertical = 'FIXED'; d.cornerRadius = 32;
    const ks = ['stop1', 'stop2', 'stop3'].filter((k) => vars.find((v) => v.name === `Medal/${n}/${k}`));
    const stops = ks.map((k, i) => {
      const v = V(`Medal/${n}/${k}`);
      return { position: ks.length === 3 ? [0, 0.55, 1][i] : i, color: { r: 0, g: 0, b: 0, a: 1 }, boundVariables: { color: { type: 'VARIABLE_ALIAS', id: v.id } } };
    });
    d.fills = [{ type: 'GRADIENT_LINEAR', gradientTransform: [[0.7, 0.7, -0.2], [-0.7, 0.7, 0.5]], gradientStops: stops }];
    await txt(d, n.slice(-1), 'gradeChip', `Medal/${n}/ink`, { name: 'Place ' + n });
    await txt(c, 'Medal/' + n, 'caption', 'Colour/text', { name: 'Label ' + n });
  }
});
const r2 = await section('Schemes', async (s) => {
  await txt(s, 'Scheme collection, mode Mint. The Colour accent, hero, onHero and onHeroMuted roles alias these (light/ in Light, dark/ in Dark).', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const p = panel(s, 'Scheme / Mint', null);
  await txt(p, 'Mint', 'sheetTitle', 'Colour/text', { name: 'Heading' });
  for (const m of ['light', 'dark']) {
    const g = wrap(p, 'Scheme ' + m, 12);
    for (const r of ['accent', 'hero', 'onHero', 'onHeroMuted']) await swatch(g, `Scheme/${m}/${r}`, `${m}/${r}`, 200);
  }
});
return { r1, r2 };

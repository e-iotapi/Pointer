const roles = vars.filter((v) => v.name.startsWith('Colour/')).map((v) => v.name);
const alias = ['accent', 'hero', 'onHero', 'onHeroMuted'];
const res = await section('Colour', async (s) => {
  await txt(s, 'Every palette role as a Colour variable. Both panels use the same variables; only the Colour mode differs (Light, Dark).', 'body', 'Colour/textMuted', { fill: true, name: 'Intro' });
  const row = box(s, 'Panels', { dir: 'HORIZONTAL', gap: 32, fillW: true });
  for (const m of ['Light', 'Dark']) {
    const p = panel(row, 'Colour / ' + m, m);
    await txt(p, m + ' mode', 'sheetTitle', 'Colour/text', { name: 'Heading' });
    const g = wrap(p, 'Swatches');
    for (const n of roles) { const r = n.slice(7); await swatch(g, r + (alias.includes(r) ? ' (Scheme)' : ''), n); }
  }
});
return res;

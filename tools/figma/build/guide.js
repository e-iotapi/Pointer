// Guide frame on page 00. Paste sections_prelude.js first. Run it last: its links point at the sections of pages 02 and 03.
// Idempotent: the "Guide" frame is rebuilt in place (same x, y).
const links = {};
for (const prefix of ['02', '03']) {
  const pg = figma.root.children.find((p) => p.name.startsWith(prefix)); await pg.loadAsync();
  links[prefix] = pg.children.filter((n) => n.type === 'SECTION').reverse().map((n) => [n.name, n.id]); // the layer list is bottom first
}
const P0 = figma.root.children.find((p) => p.id === '0:1'); await figma.setCurrentPageAsync(P0);
const old = P0.children.find((c) => c.name === 'Guide');
const g = box(P0, 'Guide', { gap: 28, pad: 64, fill: 'Colour/surface' });
g.resize(960, 100); g.layoutSizingHorizontal = 'FIXED'; g.layoutSizingVertical = 'HUG';
radius(g, 'Radii/card'); strokeV(g, 'Colour/outline');
if (old) { g.x = old.x; g.y = old.y; old.remove(); } else { g.x = 0; g.y = 0; }
const W = { fill: true };
const head = (t) => txt(g, t, 'title', 'Colour/text', { ...W, name: 'Heading ' + t });
const line = (t, c = 'Colour/text') => txt(g, t, 'body', c, { ...W, name: t.slice(0, 40) });
async function jump(name, list) {
  const row = wrap(g, name, 12);
  for (const [label, id] of list) {
    const chip = box(row, 'Link ' + label, { dir: 'HORIZONTAL', pad: 12, fill: 'Colour/background' }); radius(chip, 'Radii/chip');
    const t = await txt(chip, label, 'body', 'Colour/text', { name: label }); t.hyperlink = { type: 'NODE', value: id }; t.textDecoration = 'UNDERLINE';
  }
}
await txt(g, 'Start here', 'display', 'Colour/text', { ...W, name: 'Title' });
await line('The Pointer app as it looks today, and the parts to design new screens with.', 'Colour/textMuted');
await head('Make a new screen');
for (const t of [
  '1. Find the screen closest to what you want with the links below. Click it and copy it (Cmd C).',
  '2. Open page 05, Feature Development, and paste it (Cmd V). This copy is yours.',
  '3. Open the Assets tab on the left, search for a widget, and drag it into your copy.',
  '4. Double-click any text to change it.',
  '5. To see dark mode, select the screen. On the right, under Layer, find Variable mode and switch Colour to Dark. Charts, medals and sliders stay light.',
]) await line(t);
await head('Jump to a screen');
await jump('Screens', links['03']);
await head('Jump to widgets');
await jump('Widgets', links['02'].filter(([n]) => !n.startsWith('Admin: ')));
await jump('Admin widgets', links['02'].filter(([n]) => n.startsWith('Admin: ')));
await head('Keep it tidy');
for (const t of [
  'Do not edit page 03. It is redrawn from the app, so your changes there would be lost. Work in your copy on page 05.',
  'Pick colours from the Colour list and text from the Type styles. Then dark mode works by itself.',
  'Do not detach a widget. It would stop getting updates.',
  'The app changes only when you ask for it. Nothing you do here can break it.',
]) await line(t);
P0.backgrounds = [{ type: 'SOLID', color: { r: 0.88, g: 0.88, b: 0.86 } }];
return { id: g.id, x: g.x, y: g.y, w: g.width, h: g.height, links: links['02'].length + links['03'].length };

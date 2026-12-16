// Guide frame on page 00. Paste sections_prelude.js first. Idempotent: the "Guide" frame is rebuilt in place (same x, y).
const P0 = figma.root.children.find((p) => p.id === '0:1'); await figma.setCurrentPageAsync(P0);
const old = P0.children.find((c) => c.name === 'Guide');
const g = box(P0, 'Guide', { gap: 28, pad: 48, fill: 'Colour/surface' });
g.resize(720, 100); g.layoutSizingHorizontal = 'FIXED'; g.layoutSizingVertical = 'HUG';
radius(g, 'Radii/card'); strokeV(g, 'Colour/outline');
if (old) { g.x = old.x; g.y = old.y; old.remove(); } else { g.x = 0; g.y = 0; }
const W = { fill: true };
const head = (t) => txt(g, t, 'section', 'Colour/text', { ...W, name: 'Heading ' + t });
const line = (t, c = 'Colour/textMuted') => txt(g, t, 'body', c, { ...W, name: t.slice(0, 40) });
await txt(g, 'Pointer design file: start here', 'title', 'Colour/text', { ...W, name: 'Title' });
await line('This file is the visual source for the Pointer app. Read this once, then open the page you need from the page list at the top of the left sidebar.');
await head('What each page is for');
for (const t of [
  '00 Overview: this guide.',
  '01 Foundations: every colour, text style, spacing, radius and icon the app uses. Colours and text are variables and styles, so changing one here changes it everywhere it is used.',
  '02 Components: the app’s 107 widgets in 27 groups, built once and reused. The box with the name is the widget; a framed “Example” beside it only shows it with real content.',
  '03 Existing Screens: screens as the app draws them today, with every state at phone, tablet and desktop width. So far Semester, Stats, Calendar, More and Controls. These frames are redrawn from the app from time to time, so never edit them: work in a copy.',
  '05 Feature Development: the place for your new designs.', '04 User Flows and 06 Older Designs: nothing from the app yet.',
]) await line(t, 'Colour/text');
await head('How to make a new screen');
for (const t of [
  '1. On page 03, select the frame that looks closest to what you want and copy it (Cmd C). Open page 05 and paste it (Cmd V). On Windows use Ctrl. Your copy is yours: nothing redraws it.',
  '2. Open the Assets tab in the left sidebar, find the widget under Components, and drag it into your copy.',
  '3. Select any text and edit it in the Design panel on the right sidebar, or double-click it on the canvas.',
  '4. To check dark mode, select the screen. In the right sidebar, under Layer, find Variable mode, and switch Colour from Light to Dark. Charts, medals and sliders are pictures and keep their light colours.',
]) await line(t, 'Colour/text');
await head('Three rules');
for (const t of [
  'Pick colours from Colour. Click a fill, open the variables list, and choose a Colour name. Never type a hex value.',
  'Pick text from Type. Select text, then choose a Type style such as Type/body in the Design panel.',
  'Do not detach widgets. Edit text and options on the widget instead; detaching cuts it off from every later update.',
]) await line(t, 'Colour/text');
await head('How this reaches the app');
await line('The app’s code still decides the real look. A change made here reaches the app only when you ask for it.');
return { id: g.id, x: g.x, y: g.y, w: g.width, h: g.height };

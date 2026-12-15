// Builds the data object `T` that foundations.js expects (its `__TOKENS__`).
// Sources: tools/figma/design/tokens.json plus the Scheme and Device values read from scheme.dart, breakpoints.dart, app_nav.dart.
// usage: node foundations_data.mjs   (prints T as JSON)
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const read = (p) => readFileSync(resolve(ROOT, p), 'utf8');
// The design kit's frame widths (phone, tablet, desktop). Not in app code: the kit's own choice.
const FRAMES = [390, 768, 1440];

const h = (c) => c.hex + (c.alpha < 1 ? Math.round(c.alpha * 255).toString(16).padStart(2, '0').toUpperCase() : '');
const dartNum = (src, name) => {
  const m = src.match(new RegExp(`static const double ${name}\\s*=\\s*([\\d.]+)`));
  if (!m) throw new Error(`${name} not found`);
  return Number(m[1]);
};

export function schemeValues(src, id = 'mint') {
  const body = src.match(new RegExp(`static const ${id} = AppScheme\\(([\\s\\S]*?)\\n  \\);`))?.[1];
  if (!body) throw new Error(`scheme ${id} not found`);
  const out = {};
  for (const side of ['light', 'dark']) {
    const blk = body.match(new RegExp(`${side}:\\s*SchemeColors\\(([\\s\\S]*?)\\n    \\),?`))?.[1];
    if (!blk) throw new Error(`${id}.${side} not found`);
    out[side] = Object.fromEntries([...blk.matchAll(/(\w+):\s*Color\(0xFF([0-9A-Fa-f]{6})\)/g)].map((m) => [m[1], '#' + m[2].toUpperCase()]));
  }
  for (const side of ['light', 'dark']) if (Object.keys(out[side]).length !== 4) throw new Error(`${id}.${side}: expected 4 colours`);
  return out;
}

export function buildT(tokens = JSON.parse(read('tools/figma/design/tokens.json'))) {
  const t = tokens;
  const pal = (m) => Object.fromEntries(Object.entries(t.palette[m]).map(([k, c]) => [k, h(c)]));
  const gt = (m) => Object.fromEntries(Object.entries(t.gradeTones[m]).map(([k, o]) => [k, [h(o.fill), h(o.text)]]));
  const medals = {};
  for (const [kind, list] of Object.entries(t.medals)) list.forEach((m, i) => { medals[kind + (i + 1)] = [...m.stops.map((s) => s[1].hex), ...(m.stops.length < 3 ? [null] : []), m.ink.hex]; });
  const ts = Object.fromEntries(Object.entries(t.typeScale.styles).map(([k, s]) => [k, [s.fontSize, s.fontWeight, s.letterSpacing, s.lineHeight || 0]]));
  const maxContent = dartNum(read('lib/shared/layout/breakpoints.dart'), 'maxContentWidth');
  const rail = dartNum(read('lib/shared/widgets/app_nav.dart'), 'railWidth');
  const T = {
    light: pal('light'), dark: pal('dark'), gl: gt('light'), gd: gt('dark'), medals, ts, family: t.typeScale.family,
    radii: t.styles.standard.radii, density: t.styles.standard.density, space: t.space, sizes: t.sizes,
    device: { width: FRAMES, gutter: FRAMES.map(() => t.space.gutter), contentMax: FRAMES.map((w) => Math.min(w, maxContent)), nav: [t.sizes.nav, t.sizes.nav, rail] },
  };
  const sch = schemeValues(read('lib/shared/theme/scheme.dart'));
  for (const m of ['light', 'dark']) for (const r of ['accent', 'hero', 'onHero', 'onHeroMuted']) T[m][r] = sch[m][r];
  return T;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) console.log(JSON.stringify(buildT()));

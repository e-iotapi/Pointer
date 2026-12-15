#!/usr/bin/env node
// Exports Pointer's design tokens from lib/shared/theme/{tokens,palette,scheme,style}.dart
// into tools/figma/design/tokens.json (consumed by the HTML exporter and Figma MCP use_figma script).
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const read = (p) => readFileSync(resolve(ROOT, p), 'utf8');

function argbToCss(hex8) {
  const clean = hex8.replace(/^0x/i, '').toUpperCase();
  const a = parseInt(clean.slice(0, 2), 16) / 255;
  const r = parseInt(clean.slice(2, 4), 16);
  const g = parseInt(clean.slice(4, 6), 16);
  const b = parseInt(clean.slice(6, 8), 16);
  const hex = `#${clean.slice(2, 8)}`;
  return {
    hex,
    alpha: Number(a.toFixed(4)),
    rgba: a >= 0.999 ? hex : `rgba(${r}, ${g}, ${b}, ${Number(a.toFixed(3))})`,
    figma: { r: +(r / 255).toFixed(4), g: +(g / 255).toFixed(4), b: +(b / 255).toFixed(4), a: +a.toFixed(4) },
  };
}

function parseNumberClass(src, className) {
  const m = src.match(new RegExp(`class\\s+${className}\\s*\\{([\\s\\S]*?)\\n\\}`));
  if (!m) throw new Error(`Class ${className} not found`);
  const out = {};
  for (const hit of m[1].matchAll(/static\s+const\s+double\s+(\w+)\s*=\s*([\d.]+)\s*;/g)) {
    out[hit[1]] = Number(hit[2]);
  }
  return out;
}

function parseTypeScale(src) {
  const m = src.match(/class\s+TypeScale\s*\{([\s\S]*?)\n\}/);
  if (!m) throw new Error('TypeScale not found');
  const family = m[1].match(/static\s+const\s+family\s*=\s*'([^']+)'/)?.[1] ?? 'MontserratFull';
  const styles = {};
  for (const hit of m[1].matchAll(/static\s+const\s+(\w+)\s*=\s*TextStyle\(([\s\S]*?)\);/g)) {
    const body = hit[2];
    const num = (k, def = null) => {
      const mm = body.match(new RegExp(`${k}:\\s*(-?[\\d.]+)`));
      return mm ? Number(mm[1]) : def;
    };
    const wMatch = body.match(/fontWeight:\s*FontWeight\.w(\d+)/);
    styles[hit[1]] = {
      fontFamily: 'Montserrat',
      dartFamily: family,
      fontSize: num('fontSize', 14),
      fontWeight: wMatch ? Number(wMatch[1]) : 400,
      letterSpacing: num('letterSpacing', 0),
      lineHeight: num('height', null),
    };
  }
  return { family: 'Montserrat', dartFamily: family, styles };
}

function parsePaletteBlock(src, name) {
  const m = src.match(new RegExp(`static\\s+const\\s+${name}\\s*=\\s*AppPalette\\(([\\s\\S]*?)\\);`));
  if (!m) throw new Error(`AppPalette.${name} not found`);
  const out = {};
  for (const hit of m[1].matchAll(/(\w+):\s*Color\((0x[0-9A-Fa-f]{8})\)/g)) {
    out[hit[1]] = argbToCss(hit[2]);
  }
  return out;
}

function parseDerivedColors(src) {
  const light = {};
  const dark = {};
  const pairColor = (name, re) => {
    const m = src.match(re);
    if (!m) throw new Error(`Derived color ${name} not found`);
    dark[name] = argbToCss(m[1]);
    light[name] = argbToCss(m[2]);
  };
  pairColor('nowLine', /Color\s+get\s+nowLine\s*=>[\s\S]*?Color\((0x[0-9A-Fa-f]{8})\)\s*:\s*const\s+Color\((0x[0-9A-Fa-f]{8})\)/);
  pairColor('faint', /Color\s+get\s+faint\s*=>[\s\S]*?Color\((0x[0-9A-Fa-f]{8})\)\s*:\s*const\s+Color\((0x[0-9A-Fa-f]{8})\)/);
  pairColor('danger', /Color\s+get\s+danger\s*=>[\s\S]*?Color\((0x[0-9A-Fa-f]{8})\)\s*:\s*const\s+Color\((0x[0-9A-Fa-f]{8})\)/);
  pairColor('dangerSoft', /Color\s+get\s+dangerSoft\s*=>[\s\S]*?Color\((0x[0-9A-Fa-f]{8})\)\s*:\s*const\s+Color\((0x[0-9A-Fa-f]{8})\)/);
  pairColor('sheetFill', /Color\s+get\s+sheetFill\s*=>[\s\S]*?Color\((0x[0-9A-Fa-f]{8})\)\s*:\s*const\s+Color\((0x[0-9A-Fa-f]{8})\)/);
  pairColor('scrim', /Color\s+get\s+scrim\s*=>[\s\S]*?Color\((0x[0-9A-Fa-f]{8})\)\s*:\s*const\s+Color\((0x[0-9A-Fa-f]{8})\)/);

  const chipLight = src.match(/Color\s+get\s+chipFill\s*=>[\s\S]*?const\s+Color\((0x[0-9A-Fa-f]{8})\)/)?.[1];
  const closeLight = src.match(/Color\s+get\s+closeFill\s*=>[\s\S]*?const\s+Color\((0x[0-9A-Fa-f]{8})\)/)?.[1];
  if (chipLight) light.chipFill = argbToCss(chipLight);
  if (closeLight) light.closeFill = argbToCss(closeLight);

  for (const tone of ['noticeTone', 'waitingTone', 'rejectedTone']) {
    const m = src.match(new RegExp(`GradeTone\\s+get\\s+${tone}\\s*=>[\\s\\S]*?GradeTone\\(Color\\((0x[0-9A-Fa-f]{8})\\),\\s*Color\\((0x[0-9A-Fa-f]{8})\\)\\)[\\s\\S]*?GradeTone\\(Color\\((0x[0-9A-Fa-f]{8})\\),\\s*Color\\((0x[0-9A-Fa-f]{8})\\)\\)`));
    if (!m) throw new Error(`Derived tone ${tone} not found`);
    dark[`${tone}Fill`] = argbToCss(m[1]);
    dark[`${tone}Text`] = argbToCss(m[2]);
    light[`${tone}Fill`] = argbToCss(m[3]);
    light[`${tone}Text`] = argbToCss(m[4]);
  }
  return { light, dark };
}

function parseGradeTones(src, mapName) {
  const m = src.match(new RegExp(`const\\s+${mapName}\\s*=\\s*\\{([\\s\\S]*?)\\};`));
  if (!m) throw new Error(`${mapName} not found`);
  const out = {};
  for (const hit of m[1].matchAll(/'([^']*)'\s*:\s*GradeTone\(Color\((0x[0-9A-Fa-f]{8})\),\s*Color\((0x[0-9A-Fa-f]{8})\)\)/g)) {
    const key = hit[1] || 'blank';
    out[key] = { fill: argbToCss(hit[2]), text: argbToCss(hit[3]) };
  }
  return out;
}

// Medal(colors, ink, [stops]) lists; the boards draw them at 135 degrees. No stops means an even spread.
function parseMedals(src, name) {
  const m = src.match(new RegExp(`const\\s+${name}\\s*=\\s*\\[([\\s\\S]*?)\\n\\];`));
  if (!m) throw new Error(`${name} not found`);
  const out = [];
  for (const hit of m[1].matchAll(/Medal\(\s*\[([^\]]*)\]\s*,\s*Color\((0x[0-9A-Fa-f]{8})\)(?:\s*,\s*\[([^\]]*)\])?\s*,?\s*\)/g)) {
    const colors = [...hit[1].matchAll(/0x[0-9A-Fa-f]{8}/g)].map((c) => argbToCss(c[0]));
    const stops = hit[3] ? hit[3].split(',').map(Number) : colors.map((_, i) => i / (colors.length - 1));
    out.push({ stops: colors.map((c, i) => [stops[i], c]), ink: argbToCss(hit[2]), angle: 135 });
  }
  return out;
}

function parseSchemes(src) {
  const schemes = {};
  for (const m of src.matchAll(/static\s+const\s+(\w+)\s*=\s*AppScheme\(([\s\S]*?)\n\s*\);/g)) {
    const body = m[2];
    const id = body.match(/id:\s*'([^']+)'/)?.[1] ?? m[1];
    const label = body.match(/label:\s*'([^']+)'/)?.[1] ?? id;
    const parseSide = (side) => {
      const sm = body.match(new RegExp(`${side}:\\s*SchemeColors\\(([\\s\\S]*?)\\)`));
      const out = {};
      if (sm) {
        for (const h of sm[1].matchAll(/(\w+):\s*Color\((0x[0-9A-Fa-f]{8})\)/g)) {
          out[h[1]] = argbToCss(h[2]);
        }
      }
      return out;
    };
    schemes[id] = { label, light: parseSide('light'), dark: parseSide('dark') };
  }
  return schemes;
}

const tokensSrc = read('lib/shared/theme/tokens.dart');
const paletteSrc = read('lib/shared/theme/palette.dart');
const schemeSrc = read('lib/shared/theme/scheme.dart');

const lightBase = parsePaletteBlock(paletteSrc, 'light');
const darkBase = parsePaletteBlock(paletteSrc, 'dark');
const derived = parseDerivedColors(paletteSrc);
derived.dark.chipFill = darkBase.surfaceSunken;
derived.dark.closeFill = darkBase.surfaceSunken;

const result = {
  $schema: 'pointer-design-tokens/v1',
  source: ['lib/shared/theme/tokens.dart', 'lib/shared/theme/palette.dart', 'lib/shared/theme/scheme.dart', 'lib/shared/theme/style.dart'],
  space: parseNumberClass(tokensSrc, 'Space'),
  radii: parseNumberClass(tokensSrc, 'Radii'),
  sizes: parseNumberClass(tokensSrc, 'Sizes'),
  typeScale: parseTypeScale(tokensSrc),
  palette: {
    light: { ...lightBase, ...derived.light },
    dark: { ...darkBase, ...derived.dark },
  },
  gradeTones: {
    light: parseGradeTones(paletteSrc, '_lightTones'),
    dark: parseGradeTones(paletteSrc, '_darkTones'),
  },
  medals: { page: parseMedals(paletteSrc, 'pageMedals'), card: parseMedals(paletteSrc, 'cardMedals') },
  schemes: parseSchemes(schemeSrc),
  styles: {
    standard: {
      label: 'Standard',
      density: 1.0,
      radii: parseNumberClass(tokensSrc, 'Radii'),
    },
  },
};

const outPath = resolve(ROOT, 'tools/figma/design/tokens.json');
mkdirSync(dirname(outPath), { recursive: true });
writeFileSync(outPath, JSON.stringify(result, null, 2) + '\n');
console.log(`wrote tools/figma/design/tokens.json (${Object.keys(result.palette.light).length} palette roles, ${Object.keys(result.typeScale.styles).length} text styles, ${Object.keys(result.space).length} space, ${Object.keys(result.radii).length} radii)`);

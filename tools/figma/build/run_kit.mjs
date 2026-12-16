// Prepares the payloads that draw the kit on page 02. The MCP calls (upload_assets, use_figma) are made by the agent;
// this script writes everything they need into <work>/ :
//   batch_N.png            carrier PNG (lib + a few components), upload it, then run loader(hash, pageId)
//   arrange_<section>.png  carrier for the layout of one section (examples included)
//   plan.json              the order to run them in, with each carrier's hash
// node run_kit.mjs <outDir> <resolvedDir> <work> [--sections "A,B"] [--images images.json] [--limit 120000]
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { pngBytes, loader } from './pack.mjs';
import { hashImages, imagePaths } from './images.mjs';

// Sections a designer uses most first, then the rest, Sheets, and Feature parts last.
export const ORDER = ['Buttons & pills', 'Cards & rows', 'Badges & chips', 'Inputs & pickers', 'Navigation', 'Feedback', 'Data', 'Templates'];
// `feat`: {label:{section:label}, order:[labels]} from kit.json; feature parts follow its featureOrder.
export const sectionOrder = (names, feat = { label: {}, order: [] }) => {
  const rank = (n) => (ORDER.includes(n) ? ORDER.indexOf(n) : n === 'Sheets' ? 100 : n.startsWith('Feature parts') ? 200 : 50);
  const fi = (n) => { const i = feat.order.indexOf(feat.label[n]); return i < 0 ? 999 : i; };
  return [...new Set(names)].sort((a, b) => rank(a) - rank(b) || fi(a) - fi(b) || a.localeCompare(b));
};
const INTRO = 'Drag the component (the box with the name) into a screen. The framed "Example" beside it is only to look at: it shows the component filled with real content.';

export function plan(kit, images, { sections, limit = 120000 } = {}) {
  let comps = kit.components;
  if (sections) comps = comps.filter((c) => sections.includes(c.section));
  const batches = []; let cur = [], size = 0;
  for (const c of comps) { // kit.json order is inner parts first: keep it
    const n = JSON.stringify(c).length;
    if (cur.length && size + n > limit) { batches.push(cur); cur = []; size = 0; }
    cur.push(c); size += n;
  }
  if (cur.length) batches.push(cur);
  const label = Object.fromEntries(comps.map((c) => [c.section, c.label]));
  const names = sectionOrder(comps.map((c) => c.section), { label, order: kit.featureOrder || [] });
  // the section's title is its label ("Admin: roster"); every item keeps its class name as title
  const arranges = names.map((section) => ({
    section, intro: INTRO, ...(label[section] ? { label: label[section] } : {}),
    items: comps.filter((c) => c.section === section).map((c) => ({ cls: c.cls, doc: c.doc || '', ...(c.hint ? { hint: c.hint } : {}), ...(c.slots.length ? { example: c.variants[0].tree } : {}) })),
  }));
  // Examples are drawn after every component is final: a later batch would redraw a component and reset the texts of an example that exists already
  const order = ['lib', ...batches.map((_, i) => 'batch_' + i), ...arranges.map((_, i) => 'arrange_' + i), 'lint'];
  return { batches, arranges, names, images, order };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [out, res, work, ...rest] = process.argv.slice(2);
  const opt = (k) => { const i = rest.indexOf(k); return i >= 0 ? rest[i + 1] : undefined; };
  mkdirSync(work, { recursive: true });
  const kit = JSON.parse(readFileSync(join(res, 'kit.json'), 'utf8'));
  const sections = opt('--sections') ? opt('--sections').split(',') : undefined;
  const images = hashImages(out, imagePaths(kit)).map;
  const p = plan(kit, images, { sections, limit: +(opt('--limit') || 120000) });
  const files = [], put = (name, kind, data, withLib) => {
    const bytes = withLib ? pngBytes(kind, data) : pngBytes(kind, data, ''), hash = createHash('sha1').update(bytes).digest('hex');
    writeFileSync(join(work, name + '.png'), bytes);
    files.push({ name, png: join(work, name + '.png'), hash, bytes: bytes.length });
  };
  put('lib', 'lib', {}, true); // the script itself: re-upload only this one when lib.js changes
  p.batches.forEach((b, i) => put('batch_' + i, 'kit', { components: b, images }));
  p.arranges.forEach((a, i) => put('arrange_' + i, 'call', { fn: 'arrange', args: [a], images }));
  put('lint', 'call', { fn: 'lint', args: [] }); // checks every section: last
  const order = p.names.map((n) => p.arranges.find((a) => a.section === n).label || n); // sections are named by label on the page
  writeFileSync(join(work, 'plan.json'), JSON.stringify({ files, order }, null, 1));
  console.log(JSON.stringify({ files, order }, null, 1));
}

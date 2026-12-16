// Prepares the payloads that draw the kit on page 02. The MCP calls (upload_assets, use_figma) are made by the agent;
// this script writes everything they need into <work>/ :
//   batch_N.png            carrier PNG (lib + a few components), upload it, then run loader(hash, pageId)
//   arrange_<section>.png  carrier that draws the "Example" of one section and names it
//   layout_kit.js          the layout of page 02 with design/widget_notes.json filled in
//   plan.json              the order to run them in, with each carrier's hash
// Run the carriers in plan.json order. Then paste <work>/layout_kit.js (it places everything and writes every label),
// then sections_prelude.js + guide.js (the guide links to the sections).
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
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
const HERE = dirname(fileURLToPath(import.meta.url));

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
  // the section is named by its label ("Admin: roster"); layout_kit.js writes the titles and sentences
  const arranges = names.map((section) => ({
    section, ...(label[section] ? { label: label[section] } : {}),
    items: comps.filter((c) => c.section === section).map((c) => ({ cls: c.cls, ...(c.slots.length ? { example: c.variants[0].tree } : {}) })),
  }));
  // Examples are drawn after every component is final: a later batch would redraw a component and reset the texts of an example that exists already
  const order = ['lib', ...batches.map((_, i) => 'batch_' + i), ...arranges.map((_, i) => 'arrange_' + i), 'lint'];
  return { batches, arranges, names, images, order };
}

// layout_kit.js with the notes filled in; each widget (key `<section label>/<class>`) needs one, and each note a widget
export function layoutKit(kit, notes = JSON.parse(readFileSync(join(HERE, '../design/widget_notes.json'), 'utf8'))) {
  const have = kit.components.map((c) => `${c.label || c.section}/${c.cls}`);
  const bad = [...have.filter((k) => !(k in notes)).map((k) => 'no note: ' + k), ...Object.keys(notes).filter((k) => !have.includes(k)).map((k) => 'no widget: ' + k)];
  if (bad.length) throw new Error('widget_notes.json: ' + bad.join(', '));
  return readFileSync(join(HERE, 'layout_kit.js'), 'utf8').replace('__NOTES__', () => JSON.stringify(notes));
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
  writeFileSync(join(work, 'layout_kit.js'), layoutKit(kit)); // the whole kit, whatever --sections says
  const order = p.names.map((n) => p.arranges.find((a) => a.section === n).label || n); // sections are named by label on the page
  writeFileSync(join(work, 'plan.json'), JSON.stringify({ files, order }, null, 1));
  console.log(JSON.stringify({ files, order }, null, 1));
}

// Prepares the payloads that draw the five trial screens on page 03 (task 8b). The MCP calls are made by the agent;
// this script writes into <work>/ :  lib.png, screens_<area>_N.png (frames), layout_screens.js, plan.json.
// node run_screens.mjs <outDir> <resolvedDir> <work> [--screens more,stats] [--only "s_more/default/Phone"] [--images images.json]
// Run the carriers first, in plan.json order. Then paste <work>/layout_screens.js (it lays the page out and writes every label),
// then sections_prelude.js + guide.js (the guide links to the sections). Frames are first put on a plain grid; the layout moves them.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { pngBytes } from './pack.mjs';
import { hashImages } from './images.mjs';
import { parseStem } from '../resolve.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const DEVICES = ['Phone', 'Tablet', 'Desktop'];
// key = --screens name; id = states.toml table = screen id; titles, routes, files read from lib/ (router.dart, *_module.dart, the page files)
export const AREAS = [
  { key: 'semester', id: 'sem_actual', title: 'Semester', route: '/home', src: 'lib/features/semester/semester_page.dart', purpose: 'Your courses for this semester, with SGPA and CGPA.' },
  { key: 'stats', id: 's_stats', title: 'Stats', route: '/stats', src: 'lib/features/stats/stats_page.dart', purpose: 'How your semesters and degree credits add up.' },
  { key: 'calendar', id: 'cal_month', title: 'Calendar', route: '/calendar', src: 'lib/features/calendar/calendar_page.dart', purpose: 'Your timetable, exams and campus dates by month.' },
  { key: 'more', id: 's_more', title: 'More', route: '/more', src: 'lib/features/more/more_page.dart', purpose: 'Everything beyond the tabs: representatives, reviews, resources, settings.' },
  { key: 'controls', id: 'm_admin_home', title: 'Controls', route: '/admin', src: 'lib/admin/admin_home.dart', purpose: 'The tools an owner, admin, president or CR may use.' },
];
const SKIP = new Set(['s_stats/progress_planned']); // equals the default (states.toml)
const LABEL = { short_viewport: 'Short screen', pushed_with_back: 'With back button', cr: 'Course rep', view_as_role: 'View as role' };
export const label = (name) => LABEL[name] || name[0].toUpperCase() + name.slice(1).replaceAll('_', ' ');
const MARGIN = 48; // nothing touches the section edge
const DEV_W = { Phone: 390, Tablet: 768, Desktop: 1440 };

// states.toml: { name = "x", note = "a sentence", ... stem = "y", ... } lines under [table]
export function readStates(path = join(HERE, '../design/states.toml')) {
  const out = {}; let cur;
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    const t = line.match(/^\[(\w+)\]/); if (t) { cur = out[t[1]] = []; continue; }
    const n = line.match(/name = "([^"]+)".*\bstem = "([^"]+)"/);
    if (n && cur) cur.push({ name: n[1], stem: n[2], note: line.match(/\bnote = "([^"]*)"/)?.[1] });
  }
  return out;
}
const count = (n) => 1 + (n.c || []).reduce((s, c) => s + count(c), 0);
const walkImages = (n, set) => { if (n.image) set.add(n.image); (n.c || []).forEach((c) => walkImages(c, set)); };

// -> {sections:[{area, section, y, w, h, frames:[{id,key,screen,state,device,title,src,x,y,w,h,nodes,tree}]}]}
export function plan(resolvedDir, { screens, only, states = readStates() } = {}) {
  const sections = []; let y = 0;
  for (const area of AREAS.filter((a) => !screens || screens.includes(a.key))) {
    const list = (states[area.id] || []).filter((s) => !SKIP.has(`${area.id}/${s.name}`));
    if (!list.length) throw new Error(`states.toml has no states for ${area.id}`);
    // states.toml lists the default first (for Controls it is `owner`, the lens the app opens with)
    const frames = [];
    list.forEach((s, col) => DEVICES.forEach((device) => {
      const key = `${area.id}/${s.name}/${device}`;
      if (only && key !== only) return;
      const p = parseStem(`${s.stem}_light_${DEV_W[device]}`);
      const file = join(resolvedDir, `${p.screen}.${p.state}.${device}.json`);
      let doc; try { doc = JSON.parse(readFileSync(file, 'utf8')); } catch (e) { throw new Error(`missing tree for ${key}: ${file} (${e.code || e.message})`); }
      frames.push({ key, id: `id: ${area.id} · state: ${s.name} · device: ${device} · src: ${area.src}`, screen: area.id, state: s.name, device, col, title: `${area.title} / ${label(s.name)} / ${device}`, src: area.src, w: doc.tree.w_, h: doc.tree.h, nodes: count(doc.tree), tree: doc.tree });
    }));
    // grid: column width = widest frame in it, row height = tallest in it
    const GAP = 80, HEAD = 200, LAB = 60; // room kept above the grid for the title (layout_screens.js draws it)
    const colW = [], rowH = {};
    for (const f of frames) { colW[f.col] = Math.max(colW[f.col] || 0, f.w); rowH[f.device] = Math.max(rowH[f.device] || 0, f.h); }
    const colX = []; let x = MARGIN; colW.forEach((w, i) => { if (w !== undefined) { colX[i] = x; x += w + GAP; } });
    const rowY = {}; let ry = MARGIN + HEAD + LAB; for (const d of DEVICES) if (rowH[d]) { rowY[d] = ry; ry += rowH[d] + GAP; }
    for (const f of frames) { f.x = colX[f.col]; f.y = rowY[f.device]; }
    const w = Math.max(x - GAP, MARGIN + 1200) + MARGIN, h = ry - GAP + MARGIN; // the section holds its content plus the margin
    sections.push({ area, section: area.title, y, w, h, frames });
    y += h + 400;
  }
  return { sections };
}

// layout_screens.js with the areas filled in: all five, whatever --screens says; every drawn state needs its sentence (states.toml)
export function layoutScreens(states = readStates()) {
  const areas = AREAS.map((a) => ({ section: a.title, title: a.title, purpose: a.purpose, states: (states[a.id] || []).filter((s) => !SKIP.has(`${a.id}/${s.name}`)).map((s) => {
    if (!s.note) throw new Error(`states.toml: no note for ${a.id}/${s.name}`);
    return [s.name, label(s.name), s.note];
  }) }));
  return readFileSync(join(HERE, 'layout_screens.js'), 'utf8').replace('__AREAS__', () => JSON.stringify(areas));
}

const chunk = (frames, limit) => { // split by JSON size, like run_kit
  const out = []; let cur = [], size = 0;
  for (const f of frames) { const n = JSON.stringify(f).length; if (cur.length && size + n > limit) { out.push(cur); cur = []; size = 0; } cur.push(f); size += n; }
  if (cur.length) out.push(cur);
  return out;
};

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [out, res, work, ...rest] = process.argv.slice(2);
  const opt = (k) => { const i = rest.indexOf(k); return i >= 0 ? rest[i + 1] : undefined; };
  mkdirSync(work, { recursive: true });
  const p = plan(res, { screens: opt('--screens')?.split(','), only: opt('--only') });
  const paths = new Set(); p.sections.forEach((s) => s.frames.forEach((f) => walkImages(f.tree, paths)));
  const images = hashImages(out, [...paths].sort()).map;
  if (opt('--images')) writeFileSync(opt('--images'), JSON.stringify(images));
  const files = [], put = (name, kind, data, withLib) => {
    const bytes = withLib ? pngBytes(kind, data) : pngBytes(kind, data, ''), hash = createHash('sha1').update(bytes).digest('hex');
    writeFileSync(join(work, name + '.png'), bytes);
    const f = { name, png: join(work, name + '.png'), hash, bytes: bytes.length }; files.push(f); return f;
  };
  put('lib', 'lib', {}, true);
  const summary = [];
  for (const s of p.sections) {
    const carriers = chunk(s.frames, 120000).map((b, i) => put(`screens_${s.area.key}_${i}`, 'screens', { section: s.section, page: '03', screens: b, images }));
    summary.push({ section: s.section, y: s.y, frames: s.frames.length, nodes: s.frames.reduce((n, f) => n + f.nodes, 0), carriers: carriers.length, bytes: carriers.reduce((n, c) => n + c.bytes, 0) });
  }
  writeFileSync(join(work, 'plan.json'), JSON.stringify({ files, sections: p.sections.map((s) => ({ section: s.section, y: s.y, w: s.w, h: s.h, frames: s.frames.map(({ tree, ...f }) => f) })) }, null, 1));
  writeFileSync(join(work, 'layout_screens.js'), layoutScreens());
  console.table(summary);
  console.log('total frames', summary.reduce((n, s) => n + s.frames, 0));
}

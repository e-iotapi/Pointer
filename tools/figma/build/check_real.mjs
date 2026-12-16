// Checks on the real Figma trees, run by hand (they need files that are not in the repo, so no CI test can run them).
//   node tools/figma/build/check_real.mjs <folder>
// <folder> is a trees/ folder (exporter output; it is resolved into a temp copy) or a resolved/ folder.
import assert from 'node:assert/strict';
import { readFileSync, existsSync, mkdtempSync, cpSync, readdirSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, basename, resolve as abs } from 'node:path';
import { makeFigma } from './fake_figma.mjs';
import { plan, readStates, AREAS } from './run_screens.mjs';

const arg = process.argv[2];
if (!arg || !existsSync(arg) || !statSync(arg).isDirectory()) {
  console.error(`check_real: folder not found: ${arg ?? '(none given)'}\nusage: node tools/figma/build/check_real.mjs <folder with trees/ or resolved/>`);
  process.exit(2);
}
const dir0 = abs(arg);
const kind = basename(dir0);
if (kind !== 'trees' && kind !== 'resolved') {
  console.error(`check_real: ${dir0} is neither a trees/ nor a resolved/ folder`);
  process.exit(2);
}
const { resolveAll } = await import('../resolve.mjs');
let RES = dir0;
if (kind === 'trees') {
  const tmp = mkdtempSync(join(tmpdir(), 'figma-real-'));
  cpSync(dir0, join(tmp, 'trees'), { recursive: true });
  resolveAll(tmp);
  RES = join(tmp, 'resolved');
}
const kitFile = JSON.parse(readFileSync(join(RES, 'kit.json'), 'utf8'));
const kit = kitFile.components; // what resolveAll returns as `kit`

const lib = readFileSync(new URL('./lib.js', import.meta.url), 'utf8');
const load = (figma, data) => new Function('figma', 'data', lib)(figma, data);
const frames = (p) => p.sections.flatMap((s) => s.frames);
const P = () => plan(RES, { commit: 'test' });

const checks = [];
const check = (name, fn) => checks.push([name, fn]);

check('84 frames, unique ids and names', () => {
  const f = frames(P());
  assert.equal(f.length, 84);
  assert.equal(new Set(f.map((x) => x.id + x.device)).size, 84);
  assert.equal(new Set(f.map((x) => x.title)).size, 84);
  assert.ok(f.every((x) => x.title.split(' / ').length === 3));
});

check('every tree states.toml names for the five screens exists', () => {
  const st = readStates();
  for (const a of AREAS) assert.ok(st[a.id].length > 0);
  assert.equal(AREAS.reduce((n, a) => n + st[a.id].length, 0), 29); // 28 plus progress_planned
  for (const s of P().sections) assert.ok(s.frames.every((f) => f.tree && f.nodes > 1));
});

// The five screens with the most grouped cards place with no missing slot.
check('five_trial_screens_leave_no_missing_slot', async () => {
  const files = readdirSync(RES).filter((x) => /\.default\.Phone\.json$/.test(x) && x !== 'kit.json');
  const groups = (t) => { let n = 0; const w = (x) => { if (x.comp === 'RowGroup' || x.comp === 'InkCard' || x.comp === 'SliverRowGroup') n++; (x.c || []).forEach(w); }; w(t); return n; };
  const screens = files.map((x) => JSON.parse(readFileSync(join(RES, x), 'utf8'))).sort((a, b) => groups(b.tree) - groups(a.tree)).slice(0, 5);
  const has = (t, c) => t.comp === c || (t.c || []).some((x) => has(x, c));
  const sliver = files.map((x) => JSON.parse(readFileSync(join(RES, x), 'utf8'))).find((x) => has(x.tree, 'SliverRowGroup'));
  if (sliver && !screens.includes(sliver)) screens.push(sliver);
  assert.ok(groups(screens[0].tree) > 0);
  const names = new Set();
  const walk = (x) => { for (const p of [x.fill, x.stroke && x.stroke.c, x.text && x.text.color, x.icon && x.icon.color]) if (p && p.v) names.add(p.v); for (const r of [...(x.radius || []), x.layout && x.layout.gap, ...((x.layout && x.layout.pad) || [])]) if (r && r.v) names.add(r.v); (x.c || []).forEach(walk); };
  kit.forEach((c) => c.variants.forEach((v) => walk(v.tree))); screens.forEach((s) => walk(s.tree));
  const f = makeFigma({ variables: [...names] }), PB = load(f);
  for (const c of kit) await PB.upsertComponent(c);
  const bad = [];
  for (const s of screens) { const st = await PB.placeScreen({ screen: s.screen, state: s.state, device: s.device, title: s.screen, tree: s.tree }, 'T'); bad.push(...st.missingSlots.map((m) => s.screen + ': ' + m)); }
  assert.deepEqual(bad, []);
});

check('real_file_section_titles_and_order', async () => {
  const { plan: kitPlan } = await import('./run_kit.mjs');
  const p = kitPlan(kitFile, {});
  for (const a of p.arranges) {
    assert.ok(a.label && !/^Feature parts\//.test(a.label), 'title of ' + a.section);
    for (const it of a.items) assert.ok(!('label' in it) && /^[A-Z]\w*$/.test(it.cls), 'item title ' + it.cls);
  }
  const feats = p.arranges.filter((a) => a.section.startsWith('Feature parts')).map((a) => a.label);
  assert.deepEqual(feats, kitFile.featureOrder.filter((l) => feats.includes(l)));
});

let failed = 0;
for (const [name, fn] of checks) {
  try { await fn(); console.log('ok   ' + name); } catch (e) { failed++; console.log('FAIL ' + name + '\n     ' + String(e.message).split('\n').slice(0, 6).join('\n     ')); }
}
console.log(`${checks.length - failed}/${checks.length} checks passed on ${dir0}`);
process.exit(failed ? 1 : 0);

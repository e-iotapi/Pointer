import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { generateScreen, stale } from './codegen.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const CLI = path.join(ROOT, 'tools/figma/codegen.mjs');
const FIXTURES = path.join(ROOT, 'tools/figma/fixtures/screens');
const json = (f) => JSON.parse(fs.readFileSync(path.join(ROOT, f), 'utf8'));
const ctx = { tokens: json('tools/figma/design/tokens.json'), components: json('tools/figma/design/components.json') };
const fixture = () => json('tools/figma/fixtures/screens/s_demo_stats.json');
const out = generateScreen(fixture(), { ...ctx, format: false });
const view = out.files['lib/features/demo/views/demo_stats_view.g.dart'];

/** The fixture with long names and strings, so that lines split in every way. */
function long(n) {
  let s = JSON.stringify(fixture());
  for (const k of ['cgpa', 'courses', 'tags', 'onRefresh', 'onOpenCourse', 'onPickTag', 'searchController']) {
    s = s.split(new RegExp(`(?<=["{@$])${k}(?=["}(:])`)).join(k + 'A'.repeat(n));
  }
  return JSON.parse(s.replace('Search courses', 'x '.repeat(n)).replace('"Credits"', `"${'w'.repeat(n * 3)}"`));
}

function temp(fn, parent = os.tmpdir()) {
  const dir = fs.mkdtempSync(path.join(parent, 'codegen_tmp_'));
  try { return fn(dir); } finally { fs.rmSync(dir, { recursive: true, force: true }); }
}
const write = (root, files) => {
  for (const [f, s] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(root, f)), { recursive: true });
    fs.writeFileSync(path.join(root, f), s);
  }
};
const cli = (...args) => spawnSync(process.execPath, [CLI, ...args], { encoding: 'utf8' });

test('same design, same code', () => {
  assert.deepEqual(generateScreen(fixture(), { ...ctx, format: false }), out);
  assert.deepEqual(Object.keys(out.files).sort(), [
    'lib/features/demo/sections/summary.g.dart',
    'lib/features/demo/views/demo_stats_view.g.dart',
    'lib/features/demo/views/demo_stats_view_model.g.dart',
  ]);
});

test('no ignore comments, no hard-coded colours, fonts or shapes, a tracked source in every header', () => {
  for (const [f, s] of Object.entries(out.files)) {
    assert.doesNotMatch(s, /\/\/\s*ignore/, f);
    assert.doesNotMatch(s, /Color\(|Color\.from|Colors\.|TextStyle\(|GoogleFonts|fontFamily|fontSize|fontWeight|letterSpacing|Radius\.circular\(\s*\d|BoxShadow|Border\.all|RoundedRectangleBorder/, f);
    assert.doesNotMatch(s, /390/, f);
    assert.match(s, /^\/\/ GENERATED from tools\/figma\/design\/screens\/s_demo_stats\.json by tools\/figma\/codegen\.mjs — do not edit\.\n/, f);
  }
});

test('one sealed state per design state, actions and handles', () => {
  const model = out.files['lib/features/demo/views/demo_stats_view_model.g.dart'];
  for (const want of [/sealed class DemoStatsState/, /final class DemoStatsData extends DemoStatsState/, /final class DemoStatsEmpty extends DemoStatsState/, /class DemoStatsActions/, /class DemoStatsHandles/]) assert.match(model, want);
  assert.match(view, /class DemoStatsView extends StatelessWidget/);
  assert.match(view, /return switch \(state\)/);
});

test('the sliver stays a direct child of PageFrame, and one breakpoint switch is counted', () => {
  // Children of PageFrame start at eight spaces; a wrapper would push it deeper.
  assert.match(view, /\n      children: \[\n(.*\n)*?        SliverRowGroup\(/);
  assert.doesNotMatch(view, /\n {9,}SliverRowGroup/);
  assert.equal(out.switches, 1);
  assert.equal(view.match(/Breakpoints\.of/g).length, 1);
  assert.match(out.wiring, /Breakpoint switches: 1\./);
});

test('a section whose insides differ switches inside the section only', () => {
  const d = fixture();
  d.sections.summary = { Phone: d.sections.summary, Desktop: { ...d.sections.summary, dir: 'row' } };
  const o = generateScreen(d, { ...ctx, format: false });
  assert.equal(o.switches, 2);
  assert.match(o.files['lib/features/demo/sections/summary.g.dart'], /Breakpoints\.of/);
});

test('a sliver anywhere else is refused', () => {
  const wrapped = fixture();
  const sliver = wrapped.layouts.data.Phone.c.pop();
  wrapped.layouts.data.Phone.c.push({ t: 'frame', name: 'wrap', dir: 'col', c: [sliver] });
  assert.throws(() => generateScreen(wrapped, ctx), /direct child of PageFrame/);
  const sectioned = fixture();
  sectioned.sections.summary.c.push(sectioned.layouts.data.Phone.c.pop());
  assert.throws(() => generateScreen(sectioned, ctx), /holds a sliver/);
});

test('the wiring brief lists every field, action and handle', () => {
  for (const want of ['cgpa', 'credits', 'courses', 'tags', 'onRefresh', 'onOpenCourse', 'onPickTag', 'onSearch', 'searchController', 'FIXTURE', 'reads per user per day', 'heads marker']) assert.ok(out.wiring.includes(want), want);
});

test('the layout is the one dart format gives', () => {
  for (const d of [fixture(), long(6), long(17), long(31)]) {
    const ours = generateScreen(d, { ...ctx, format: false }).files;
    assert.deepEqual(ours, generateScreen(d, ctx).files);
  }
});

test('--check: the committed screens are current, and an empty folder is clean', () => {
  const repo = cli('--check');
  assert.equal(repo.status, 0, repo.stderr);
  assert.match(repo.stdout, /^\d+ screens/);
  temp((empty) => {
    const r = cli('--check', '--screens-dir', empty, '--out-root', empty);
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /^0 screens/);
  });
});

test('"when" shows a list child only while its bool field is true', () => {
  const d = fixture();
  const state = Object.keys(d.states)[0];
  d.states[state].fields.showMore = 'bool';
  d.layouts[state].Phone.c.push({ t: 'comp', comp: 'Note', name: 'more', when: 'showMore', props: { text: 'More' } });
  const v = generateScreen(d, { ...ctx, format: false }).files['lib/features/demo/views/demo_stats_view.g.dart'];
  assert.match(v, /if \(v\.showMore\) Note\('More'\)/);
  d.states[state].fields.showMore = 'String';
  assert.throws(() => generateScreen(d, ctx), /is not a bool/);
});

test('a header text is wrapped in Semantics(header: true)', () => {
  const d = fixture();
  const state = Object.keys(d.states)[0];
  d.layouts[state].Phone.c.push({ t: 'text', name: 'title', lit: true, text: 'Stats', style: 'title', header: true });
  const v = generateScreen(d, { ...ctx, format: false }).files['lib/features/demo/views/demo_stats_view.g.dart'];
  assert.match(v, /Semantics\(\s*header: true,\s*child: Text\('Stats'/);
});

test('an m_ screen drops its prefix like an s_ screen', () => {
  const d = fixture();
  d.screen = 'm_demo_stats';
  assert.ok(generateScreen(d, { ...ctx, format: false }).files['lib/features/demo/views/demo_stats_view.g.dart']);
});

test('--check: passes what was written, then reports stale, missing and orphaned files', () => {
  temp((dir) => {
    const args = ['--screens-dir', FIXTURES, '--out-root', dir, '--wiring-dir', path.join(dir, 'wiring')];
    assert.equal(cli(...args).status, 0);
    assert.ok(fs.existsSync(path.join(dir, 'wiring/s_demo_stats.md')));
    assert.equal(cli('--check', ...args).status, 0);
    const [edited, missing] = Object.keys(out.files);
    fs.appendFileSync(path.join(dir, edited), '\n');
    fs.rmSync(path.join(dir, missing));
    const r = cli('--check', ...args);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /is stale/);
    assert.match(r.stderr, /is missing/);
    write(dir, { 'lib/features/demo/views/gone_view.g.dart': view });
    assert.match(stale(dir, {}).join('\n'), /gone_view\.g\.dart has no design/);
  });
});

test('the generated files analyze clean', { timeout: 600000 }, () => {
  // Inside the repo so package imports resolve, outside lib/ and build/ (which the analyzer skips).
  temp((dir) => {
    write(dir, out.files);
    const widths = long(17);
    widths.feature = 'demo_long';
    write(dir, generateScreen(widths, { ...ctx, format: false }).files);
    const analyze = () => spawnSync('flutter', ['analyze', '--no-pub', '--no-fatal-infos', path.basename(dir)], { cwd: ROOT, encoding: 'utf8' });
    const clean = analyze();
    assert.equal(clean.status, 0, clean.stdout + clean.stderr);
    assert.match(clean.stdout, /No issues found/);
    // Prove the folder was really analyzed.
    fs.writeFileSync(path.join(dir, 'broken.dart'), 'int x = 1.5;\n');
    assert.notEqual(analyze().status, 0);
  }, ROOT);
});

test('a Widget field is a part the page builds, placed by a code_owned node; a size prop is a sizes token', () => {
  const d = fixture();
  d.states.data.fields.chart = 'Widget';
  const header = d.layouts.data.Phone.c[0].c[0].c[0].c[0];
  header.props.size = 'minTouch';
  for (const dev of ['Phone', 'Tablet', 'Desktop']) d.layouts.data[dev].c.splice(1, 0, { t: 'code_owned', field: 'chart' });
  const files = generateScreen(d, { ...ctx, format: false }).files;
  assert.match(files['lib/features/demo/views/demo_stats_view.g.dart'], /\n\s+v\.chart,\n/);
  assert.match(files['lib/features/demo/views/demo_stats_view.g.dart'], /size: Sizes\.minTouch/);
  assert.match(files['lib/features/demo/views/demo_stats_view_model.g.dart'], /final Widget chart;/);

  header.props.size = 'huge';
  assert.throws(() => generateScreen(d, { ...ctx, format: false }), /"huge" is not a sizes token/);
  header.props.size = 'minTouch';
  d.layouts.data.Phone.c[1] = { t: 'code_owned', field: 'cgpa' };
  assert.throws(() => generateScreen(d, { ...ctx, format: false }), /"cgpa" is not a Widget field/);
  d.layouts.data.Phone.c[1] = { t: 'text', style: 'body', field: 'chart', name: '{chart}', text: 'x' };
  assert.throws(() => generateScreen(d, { ...ctx, format: false }), /a widget is not text/);
  const listed = fixture();
  listed.states.data.fields.courses.list.chart = 'Widget';
  assert.throws(() => generateScreen(listed, { ...ctx, format: false }), /type must be/);
});

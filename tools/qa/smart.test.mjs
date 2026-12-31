// Tests for tools/qa/smart.mjs. Run: node --test tools/qa/smart.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { planChecks, affectedTests, dartImports, stepsFor, groupPhases, runSteps, renderPlan, changedFiles, filterPreexistingUnformatted, HEAVY_TAGS, ROOT } from './smart.mjs';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { loadToml } from '../flows/check.mjs';

// The real registry, so a test breaks when a flow's covers stop matching what it claims.
const FLOWS = loadToml(join(ROOT, 'contracts/flows.toml')).flows;
const JOURNEYS = [...new Set(FLOWS.map((f) => f.journey)), 'test/journeys/fuzz_cgpa_test.dart'].sort();
const CAL = 'lib/features/calendar/calendar_page.dart';
const EDGES = {
  'test/calendar/calendar_page_test.dart': [CAL],
  'test/calendar/other_test.dart': ['lib/features/calendar/model.dart'],
  'lib/features/calendar/model.dart': [],
  'test/journeys/calendar_journey_test.dart': ['test/journeys/harness.dart'],
  'test/journeys/harness.dart': ['lib/app/router.dart'],
  'lib/app/router.dart': [CAL, 'lib/shared/widgets/app_card.dart'],
  'test/ui/student_screens_test.dart': ['lib/app/router.dart'],
  'test/shared/app_card_test.dart': ['lib/shared/widgets/app_card.dart'],
  [CAL]: ['lib/shared/widgets/app_card.dart'],
};
const plan = (changedFiles, o = {}) =>
  planChecks({ changedFiles, flows: FLOWS, importEdges: EDGES, journeyFiles: JOURNEYS, legacy: ['lib/main.dart', 'lib/sync.dart'], ...o });

test('(a) one calendar file: its tests, its journey, the replay and /calendar; no rules, worker or heavy tags', () => {
  const p = plan([CAL]);
  assert.deepEqual(p.dartFormatCheck, [CAL]);
  // router.dart imports the page, so the router's test users reach it too; journeys are left to the registry.
  assert.deepEqual(p.dartTests, ['test/calendar/calendar_page_test.dart', 'test/ui/student_screens_test.dart']);
  assert.equal(p.dartFull, false);
  assert.deepEqual(p.dartExcludeTags, HEAVY_TAGS);
  assert.ok(p.dartExcludeTags.includes('ui_render'));
  assert.deepEqual(p.journeyTests, ['test/journeys/calendar_journey_test.dart']);
  assert.equal(p.replayRules, true);
  assert.equal(p.rulesTests, false);
  assert.equal(p.workerTests, false);
  assert.equal(p.flowCheck, true);
  assert.deepEqual(p.crawlerRoutes, ['/calendar']);
  assert.match(p.skipReasons.rulesTests, /^skipped/);
  assert.match(p.skipReasons.workerTests, /^skipped/);
  assert.match(p.skipReasons.journeyTests, /calendar/);
});

test('(b) docs only: nothing heavy runs', () => {
  const p = plan(['docs/topics/07_testing_and_tooling.md', 'README.md']);
  assert.deepEqual([p.dartFormatCheck, p.dartTests, p.journeyTests, p.crawlerRoutes], [[], [], [], []]);
  assert.deepEqual([p.dartFull, p.replayRules, p.rulesTests, p.workerTests, p.flowCheck], [false, false, false, false, false]);
  assert.deepEqual(p.dartExcludeTags, HEAVY_TAGS);
  for (const k of ['dartTests', 'journeyTests', 'replayRules', 'rulesTests', 'workerTests', 'flowCheck', 'crawlerRoutes'])
    assert.match(p.skipReasons[k], /^skipped/, k);
});

test('(c) server only: the Worker tests alone', () => {
  const p = plan(['server/src/index.ts', 'server/test/routes.test.ts']);
  assert.equal(p.workerTests, true);
  assert.deepEqual([p.dartTests, p.journeyTests, p.crawlerRoutes, p.dartFormatCheck], [[], [], [], []]);
  assert.deepEqual([p.dartFull, p.replayRules, p.rulesTests, p.flowCheck], [false, false, false, false]);
});

test('(d) rules only: the rules tests and the replay of recorded writes', () => {
  const p = plan(['firestore/rules/14_reviews.rules', 'firestore.rules']);
  assert.equal(p.rulesTests, true);
  assert.equal(p.replayRules, true);
  assert.match(p.skipReasons.replayRules, /rules changed/);
  assert.deepEqual([p.dartTests, p.journeyTests, p.crawlerRoutes], [[], [], []]);
  assert.deepEqual([p.dartFull, p.workerTests, p.flowCheck], [false, false, false]);
  // The rules build and the rules tests count too; the build alone does not need a replay.
  assert.equal(plan(['test/rules/reviews.test.mjs']).replayRules, true);
  const build = plan(['tools/rules/build.mjs']);
  assert.deepEqual([build.rulesTests, build.replayRules], [true, false]);
});

test('(e) router: the full Dart suite, every journey and every route', () => {
  const p = plan(['lib/app/router.dart']);
  assert.equal(p.dartFull, true);
  assert.deepEqual(p.dartTests, []);
  assert.deepEqual(p.journeyTests, JOURNEYS);
  assert.deepEqual(p.crawlerRoutes, ['*']);
  assert.equal(p.replayRules, true);
  assert.equal(p.flowCheck, true);
  assert.match(p.skipReasons.dartTests, /full suite: lib\/app\/router\.dart/);
  for (const f of ['lib/main.dart', 'lib/sync.dart', 'pubspec.yaml', 'analysis_options.yaml'])
    assert.equal(plan([f]).dartFull, true, f);
  // A legacy file is tested but never formatted.
  assert.deepEqual(plan(['lib/main.dart']).dartFormatCheck, []);
});

test('(e2) the journey harness: every journey, only the tests that import it', () => {
  const p = plan(['test/journeys/harness.dart']);
  assert.deepEqual(p.journeyTests, JOURNEYS);
  assert.equal(p.dartFull, false);
  assert.deepEqual(p.dartTests, []);
  assert.equal(p.flowCheck, true);
});

test('(f) theme or shared widget: heavy tags included, every journey and route', () => {
  for (const f of ['lib/shared/widgets/app_card.dart', 'lib/shared/theme/palette.dart']) {
    const p = plan([f]);
    assert.deepEqual(p.dartExcludeTags, [], f);
    assert.ok(!p.dartExcludeTags.includes('ui_render'));
    assert.deepEqual(p.journeyTests, JOURNEYS, f);
    assert.deepEqual(p.crawlerRoutes, ['*'], f);
    assert.match(p.skipReasons.dartExcludeTags, /heavy tags included/);
  }
  assert.ok(plan(['lib/shared/widgets/app_card.dart']).dartTests.includes('test/shared/app_card_test.dart'));
  for (const f of ['test/ui/student_screens_test.dart', 'test/figma/export_kit_test.dart', 'test/perf/pulse_test.dart', 'test/backtest/probes_test.dart'])
    assert.deepEqual(plan([f]).dartExcludeTags, [], f);
});

test('a flow-scoped admin file: that flow\'s journey and routes only', () => {
  const p = plan(['lib/admin/notices.dart']);
  assert.deepEqual(p.journeyTests, ['test/journeys/admin_controls_journey_test.dart']);
  assert.ok(p.crawlerRoutes.includes('/admin/notices'));
  assert.ok(!p.crawlerRoutes.includes('*'));
});

test('an edited journey runs itself; build/ and .dart_tool/ are ignored', () => {
  const p = plan(['test/journeys/marks_journey_test.dart', 'build/qa/x.json', '.dart_tool/y']);
  assert.deepEqual(p.changedFiles, ['test/journeys/marks_journey_test.dart']);
  assert.deepEqual(p.journeyTests, ['test/journeys/marks_journey_test.dart']);
  assert.deepEqual(p.crawlerRoutes, []);
});

test('--browser crawls every route when nothing is scoped', () => {
  assert.deepEqual(plan(['README.md'], { forceBrowser: true }).crawlerRoutes, ['*']);
  assert.deepEqual(plan([CAL], { forceBrowser: true }).crawlerRoutes, ['/calendar']);
});

test('affectedTests and dartImports mirror verify.py', () => {
  assert.deepEqual(dartImports('test/a/b_test.dart', "import 'package:cgpa_calculator/x/y.dart';\nimport '../h.dart';\nimport 'package:flutter/material.dart';\nimport 'dart:io';\npart 'c.dart';\n"),
    ['lib/x/y.dart', 'test/h.dart', 'test/a/c.dart']);
  const cyc = { 'lib/a.dart': ['lib/b.dart'], 'lib/b.dart': ['lib/a.dart'], 'test/a_test.dart': ['lib/a.dart'] };
  assert.deepEqual(affectedTests(['lib/b.dart'], cyc), ['test/a_test.dart']);
  assert.deepEqual(affectedTests(['README.md'], cyc), []);
});

test('stepsFor: heavy steps go through heavy.sh, flutter test always has --timeout 60s', () => {
  const steps = stepsFor(plan([CAL, 'firestore.rules', 'server/src/x.ts']), { browser: true });
  const names = steps.map((s) => s[0]);
  assert.deepEqual(names, ['flow check', 'format', 'dart tests', 'journeys', 'rules replay', 'rules build', 'rules tests', 'worker tests', 'crawler']);
  for (const [name, argv] of steps.filter((s) => s[1].includes('flutter'))) {
    assert.equal(argv[0], 'tools/qa/heavy.sh', name);
    assert.deepEqual(argv.slice(1, 5), ['flutter', 'test', '--timeout', '60s'], name);
  }
  const dart = steps.find((s) => s[0] === 'dart tests')[1];
  assert.equal(dart[dart.indexOf('--exclude-tags') + 1], HEAVY_TAGS.join(','));
  assert.deepEqual(steps.find((s) => s[0] === 'journeys')[2], { RECORD_WRITES: '1' });
  assert.ok(steps.find((s) => s[0] === 'rules tests')[1].includes('emulators:exec'));
  assert.equal(steps.find((s) => s[0] === 'crawler')[2].CRAWL_ROUTES, '/calendar');
  assert.ok(!stepsFor(plan([CAL])).some((s) => s[0] === 'crawler'), 'no crawl without --browser');
  assert.deepEqual(stepsFor(plan(['README.md'])), []);
  const full = stepsFor(plan(['lib/app/router.dart'])).find((s) => s[0] === 'dart tests (full)')[1];
  assert.ok(!full.includes('--exclude-tags'));
});

test('renderPlan names every suite', () => {
  const t = renderPlan(plan([CAL]));
  for (const k of ['format', 'dart tests', 'exclude tags', 'journeys', 'rules replay', 'rules tests', 'worker tests', 'flow check', 'crawler routes'])
    assert.ok(t.includes(k), k);
});

test('CLI --local --json prints a parseable plan and exits 0 without running anything', () => {
  const r = spawnSync(process.execPath, ['tools/qa/smart.mjs', '--local', '--json'], { cwd: ROOT, encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  const p = JSON.parse(r.stdout);
  for (const k of ['dartFormatCheck', 'dartTests', 'dartFull', 'dartExcludeTags', 'journeyTests', 'replayRules', 'rulesTests', 'workerTests', 'flowCheck', 'crawlerRoutes', 'skipReasons'])
    assert.ok(k in p, k);
});

test('changedFiles with includeLocal: false and CLI --base HEAD ignore working tree', () => {
  assert.deepEqual(changedFiles({ base: 'HEAD', includeLocal: false }), []);
  const r = spawnSync(process.execPath, ['tools/qa/smart.mjs', '--base', 'HEAD', '--json'], { cwd: ROOT, encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  const p = JSON.parse(r.stdout);
  assert.deepEqual(p.changedFiles, []);
});

test('filterPreexistingUnformatted separates new, pre-existing unformatted, and regressed files', () => {
  const stub = (cmd, args) => {
    if (cmd === 'git' && args[0] === 'show') {
      const file = args[1].split(':')[1];
      if (file === 'new.dart') return { status: 128, stdout: '' };
      return { status: 0, stdout: `// ${file}\n` };
    }
    if (cmd === 'dart' && args[0] === 'format') {
      const file = args[args.indexOf('--stdin-name') + 1];
      if (file === 'old_unformatted.dart') return { status: 1, stdout: '' };
      if (file === 'was_formatted.dart') return { status: 0, stdout: '' };
    }
    throw new Error(`unexpected call: ${cmd} ${args.join(' ')}`);
  };
  const res = filterPreexistingUnformatted(['new.dart', 'old_unformatted.dart', 'was_formatted.dart'], { ref: 'base123', runCmd: stub });
  assert.deepEqual(res, { bad: ['new.dart', 'was_formatted.dart'], skipped: ['old_unformatted.dart'] });
});

test('stepsFor --skip-rules drops the rules build and tests, keeps the replay on the emulator lane', () => {
  const p = plan([CAL, 'firestore.rules']);
  const names = (o) => stepsFor(p, o).map((st) => st[0]);
  assert.ok(names().includes('rules tests') && names().includes('rules build'));
  assert.deepEqual(names({ skipRules: true }).filter((n) => n.startsWith('rules')), ['rules replay']);
  const replay = stepsFor(p, { skipRules: true }).find((st) => st[0] === 'rules replay');
  assert.deepEqual(replay.slice(1), [['tools/qa/heavy.sh', 'node', 'tools/flows/replay_rules.mjs'], { POINTER_LANE: 'emu' }]);
});

test('groupPhases: light steps at once, then the compute chain beside the emulator chain, then the crawler', () => {
  const steps = stepsFor(plan([CAL, 'firestore.rules', 'server/src/x.ts']), { browser: true });
  const shape = groupPhases(steps).map((phase) => phase.map((chain) => chain.map((st) => st[0])));
  assert.deepEqual(shape, [
    [['flow check'], ['format'], ['worker tests']],
    [['dart tests', 'journeys', 'rules replay'], ['rules build', 'rules tests']],
    [['crawler']],
  ]);
  const full = groupPhases(stepsFor(plan(['lib/app/router.dart']), { skipRules: true })).map((ph) => ph.map((c) => c.map((st) => st[0])));
  assert.deepEqual(full[1][0][0], 'dart tests (full)');
  assert.deepEqual(groupPhases([]), []);
});

// Two phase-1 steps: "flow check" waits up to 3 s for the file "worker tests" writes. Only side by side
// can it see it, so --serial (flow check first) fails it, and the default run passes.
test('runSteps runs a phase at once, --serial one by one in order, each output printed whole; exit 1 on a failure', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'smart-'));
  try {
    const mark = join(dir, 'mark'), order = join(dir, 'order');
    const wait = `const fs=require('fs');fs.appendFileSync(${JSON.stringify(order)},'a');const t=Date.now();`
      + `(function p(){if(fs.existsSync(${JSON.stringify(mark)})){console.log('saw it');process.exit(0)}if(Date.now()-t>3000)process.exit(1);setTimeout(p,20)})()`;
    const write = `const fs=require('fs');fs.appendFileSync(${JSON.stringify(order)},'b');fs.writeFileSync(${JSON.stringify(mark)},'');console.log('wrote it')`;
    const steps = [['flow check', ['node', '-e', wait]], ['worker tests', ['node', '-e', write]]];
    const out = [];
    assert.equal(await runSteps(steps, { log: (l) => out.push(l) }), 0);
    assert.ok(out.some((l) => l.startsWith('smart: flow check:') && l.includes('saw it') && l.endsWith('smart: flow check: ok')), out.join('\n'));
    assert.equal(out.at(-1), 'smart: ok (2 step(s))');
    rmSync(mark); rmSync(order);
    out.length = 0;
    assert.equal(await runSteps(steps, { serial: true, log: (l) => out.push(l) }), 1);
    assert.equal(readFileSync(order, 'utf8'), 'ab');
    assert.equal(out.at(-1), 'smart: FAILED flow check');
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test('the data files alone run the full Dart suite; the capability contract runs the rules tests too', () => {
  for (const f of ['config/grades.toml', 'assets/catalog.json', 'contracts/capabilities.json']) {
    const p = plan([f]);
    assert.equal(p.dartFull, true, f);
    assert.deepEqual(p.journeyTests, JOURNEYS, f);
    assert.equal(p.rulesTests, f === 'contracts/capabilities.json', f);
    assert.ok(stepsFor(p).some(([name]) => name === 'dart tests (full)'), f);
  }
});

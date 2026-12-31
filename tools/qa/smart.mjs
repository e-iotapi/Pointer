#!/usr/bin/env node
// Impact-scoped checks: from the changed files, the smallest complete set of checks (format, the
// Dart tests that import a change, the journeys whose flow covers it, the rules replay, rules,
// Worker, flow registry, browser crawl routes) and why each heavy suite runs or is skipped.
// Usage (repo root): node tools/qa/smart.mjs [--base origin/pointer-dev | --local] [--browser]
//                                            [--dry-run] [--json] [--run [--serial] [--skip-rules]]
//   Prints the plan (JSON with --json) and exits 0; --run executes it (heavy steps through
//   tools/qa/heavy.sh, flutter test with --timeout 60s) and exits 1 when a step fails.
//   --run runs independent steps at once (groupPhases), each step's output printed whole when it ends;
//   --serial runs them one by one. --skip-rules leaves out the rules build and tests (check.yml runs them
//   in their own job). The browser crawl runs only with --browser (it needs a web build).
import { existsSync, readFileSync, readdirSync, rmSync, statSync } from 'node:fs';
import { spawn, spawnSync } from 'node:child_process';
import { connect } from 'node:net';
import { dirname, join, posix, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { config, lines, matches } from '../fresh/common.mjs';
import { loadToml, REGISTRY } from '../flows/check.mjs';

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
export const HEAVY_TAGS = ['ui_render', 'figma_export', 'perf', 'backtest'];
// verify.py FULL_SUITE plus the router: a change here reaches every test and every screen.
export const FULL_TRIGGERS = ['lib/main.dart', 'lib/sync.dart', 'lib/app/router.dart', 'pubspec.yaml', 'pubspec.lock',
  'test/flutter_test_config.dart', 'analysis_options.yaml',
  // Data the Dart code and its tests read; no import shows who does.
  'config/grades.toml', 'assets/catalog.json', 'contracts/capabilities.json'];
// What the heavy-tagged tests render or measure.
const HEAVY_INPUTS = ['lib/shared/theme/**', 'lib/shared/widgets/**', 'test/ui/**', 'test/figma/**', 'test/perf/**', 'test/backtest/**'];
// The journeys' shared machinery: a change here can break any journey.
const JOURNEY_CORE = ['test/journeys/harness.dart', 'test/journeys/recording_firestore.dart', 'test/journeys/fuzz.dart',
  'test/helpers/fake_seed.dart', 'test/helpers/fake_data.dart', 'agent_toolchains/ui_check/ui_checks.dart'];
const WEB_AUTH = ['web/**', 'lib/features/auth/**', 'lib/auth_util.dart', 'lib/core/env/**'];
const RULES = ['firestore.rules', 'firestore/rules/**'];
const FLOW_INPUTS = ['lib/**', REGISTRY, 'test/app/route_contract.txt', 'test/journeys/**', 'tools/flows/**', 'tools/e2e/specs/**'];
const JOURNEY_RE = /^test\/journeys\/[a-z0-9_]+_test\.dart$/;
const IGNORED = /^(build|\.dart_tool)\//;

const IMPORT = /^\s*(?:import|export|part)\s+['"]([^'"]+)['"]/gm;

/// Repo-relative dart files [path] imports, exports or parts (verify.py _imports).
export function dartImports(path, src) {
  const out = [];
  for (const [, u] of src.matchAll(IMPORT)) {
    if (u.startsWith('package:cgpa_calculator/')) out.push(`lib/${u.slice('package:cgpa_calculator/'.length)}`);
    else if (!u.startsWith('package:') && !u.startsWith('dart:')) out.push(posix.normalize(posix.join(posix.dirname(path), u)));
  }
  return out;
}

/// file -> files it imports, for every .dart file under lib/ and test/.
export function buildImportEdges(root = ROOT) {
  const edges = {};
  const walk = (dir) => {
    for (const n of readdirSync(join(root, dir))) {
      const rel = `${dir}/${n}`;
      if (statSync(join(root, rel)).isDirectory()) walk(rel);
      else if (n.endsWith('.dart')) edges[rel] = dartImports(rel, readFileSync(join(root, rel), 'utf8'));
    }
  };
  for (const top of ['lib', 'test']) if (existsSync(join(root, top))) walk(top);
  return edges;
}

/// Test files whose import closure reaches a changed file (verify.py affected_tests), journeys left
/// to the flow registry.
export function affectedTests(changed, importEdges) {
  const users = {};
  for (const [f, deps] of Object.entries(importEdges)) for (const d of deps) (users[d] ??= new Set()).add(f);
  const hit = new Set(), todo = changed.filter((f) => f.endsWith('.dart'));
  while (todo.length) {
    const f = todo.pop();
    if (hit.has(f)) continue;
    hit.add(f);
    todo.push(...(users[f] ?? []));
  }
  return [...hit].filter((f) => f.startsWith('test/') && f.endsWith('_test.dart') && !f.startsWith('test/journeys/')).sort();
}

const uniq = (a) => [...new Set(a)];

/// The plan. flows: contracts/flows.toml [[flows]]; importEdges: buildImportEdges(); journeyFiles:
/// every test/journeys/*_test.dart (default: the flows' journeys); legacy: pointer.toml repo.legacy.
export function planChecks({ changedFiles, flows = [], importEdges = {}, forceBrowser = false, journeyFiles, legacy = [] }) {
  const changed = uniq(changedFiles.filter((f) => f && !IGNORED.test(f)));
  const any = (globs) => changed.some((f) => matches(globs, f));
  const allJourneys = uniq(journeyFiles ?? flows.map((f) => f.journey)).sort();
  const dart = changed.filter((f) => f.endsWith('.dart'));
  const full = any(FULL_TRIGGERS);
  const heavy = full || any(HEAVY_INPUTS);
  const hitFlows = flows.filter((f) => any(f.covers ?? []));
  // lib/ code no flow claims (core, shared widgets, theme) can show on any screen: no scoping.
  const uncovered = changed.filter((f) => f.startsWith('lib/') && !flows.some((fl) => matches(fl.covers ?? [], f)));
  const journeysAll = full || any(JOURNEY_CORE) || uncovered.length > 0;
  const rulesChanged = any(RULES);
  const why = {};

  const dartFormatCheck = dart.filter((f) => !matches(legacy, f));
  const dartFull = full;
  const dartTests = dart.length && !full ? affectedTests(dart, importEdges) : [];
  why.dartTests = full ? `full suite: ${changed.filter((f) => matches(FULL_TRIGGERS, f)).join(', ')} reaches every test`
    : !dart.length ? 'skipped: no .dart file changed'
      : `${dartTests.length} test file(s) import a changed .dart file`;
  const dartExcludeTags = heavy ? [] : HEAVY_TAGS;
  why.dartExcludeTags = heavy ? 'heavy tags included: theme, shared widgets, render/figma/perf/backtest tests or a full-suite file changed'
    : `excluded ${HEAVY_TAGS.join(', ')}: nothing they render or measure changed`;

  const journeyTests = journeysAll ? allJourneys
    : uniq([...hitFlows.map((f) => f.journey), ...changed.filter((f) => JOURNEY_RE.test(f))]).sort();
  why.journeyTests = journeysAll
    ? `all journeys: ${full ? 'a full-suite file' : any(JOURNEY_CORE) ? 'the journey harness' : `lib file(s) no flow covers (${uncovered.join(', ')})`} changed`
    : journeyTests.length ? `flows ${hitFlows.map((f) => f.id).join(', ') || '(journey files edited)'} cover the change`
      : 'skipped: no flow covers a changed file';

  const replayFlow = hitFlows.some((f) => f.replays_writes) || (journeysAll && flows.some((f) => f.replays_writes));
  const replayRules = rulesChanged || any(['test/rules/**']) || (replayFlow && journeyTests.length > 0);
  why.replayRules = replayRules
    ? (rulesChanged || any(['test/rules/**']) ? 'the rules changed: replay the recorded app writes against them' : 'a flow that replays its writes changed')
    : 'skipped: neither the rules nor a write-replaying flow changed';

  // test/rules/parity.test.mjs compares the rules with the capability contract.
  const rulesTests = any([...RULES, 'tools/rules/**', 'test/rules/**', 'contracts/capabilities.json']);
  why.rulesTests = rulesTests ? 'firestore.rules, its parts, the build, the rules tests or the capability contract changed' : 'skipped: rules untouched';
  const workerTests = any(['server/**']);
  why.workerTests = workerTests ? 'server/ changed' : 'skipped: server/ untouched';
  const flowCheck = any(FLOW_INPUTS);
  why.flowCheck = flowCheck ? 'lib/, the flow registry, route contract, journeys or e2e specs changed' : 'skipped: nothing the flow registry checks changed';

  const crawlAll = full || any(WEB_AUTH) || uncovered.length > 0;
  let crawlerRoutes = crawlAll ? ['*'] : uniq(hitFlows.flatMap((f) => f.routes ?? [])).sort();
  if (forceBrowser && !crawlerRoutes.length) crawlerRoutes = ['*'];
  why.crawlerRoutes = crawlAll ? 'every route: a full-suite file, the router, web, auth or lib code no flow covers changed'
    : crawlerRoutes.length && hitFlows.length ? `routes of flows ${hitFlows.map((f) => f.id).join(', ')}`
      : forceBrowser ? 'every route: --browser with nothing scoped' : 'skipped: no screen, route or web file changed';

  return {
    changedFiles: changed, dartFormatCheck, dartTests, dartFull, dartExcludeTags, journeyTests,
    replayRules, rulesTests, workerTests, flowCheck, crawlerRoutes, skipReasons: why,
  };
}

/// A readable table of [plan].
export function renderPlan(plan) {
  const list = (a) => (a.length ? a.join(' ') : '-');
  const row = (k, v) => `${k.padEnd(16)} ${v}`;
  const r = plan.skipReasons;
  return [
    `smart: ${plan.changedFiles.length} changed file(s)`,
    row('format', `${plan.dartFormatCheck.length} file(s)`),
    row('dart tests', `${plan.dartFull ? 'FULL SUITE' : list(plan.dartTests)}  (${r.dartTests})`),
    row('exclude tags', `${list(plan.dartExcludeTags)}  (${r.dartExcludeTags})`),
    row('journeys', `${list(plan.journeyTests)}  (${r.journeyTests})`),
    row('rules replay', `${plan.replayRules ? 'yes' : 'no'}  (${r.replayRules})`),
    row('rules tests', `${plan.rulesTests ? 'yes' : 'no'}  (${r.rulesTests})`),
    row('worker tests', `${plan.workerTests ? 'yes' : 'no'}  (${r.workerTests})`),
    row('flow check', `${plan.flowCheck ? 'yes' : 'no'}  (${r.flowCheck})`),
    row('crawler routes', `${list(plan.crawlerRoutes)}  (${r.crawlerRoutes})`),
  ].join('\n');
}

// ---- CLI --------------------------------------------------------------------

const git = (...a) => {
  const r = spawnSync('git', a, { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 28 });
  if (r.status !== 0) throw new Error(`git ${a.join(' ')}: ${r.stderr.trim()}`);
  return lines(r.stdout);
};

/// Changed files: base...HEAD when [base] is set, plus the working tree when [includeLocal] is true.
export function changedFiles({ base = null, includeLocal = true } = {}) {
  const local = includeLocal
    ? [...git('diff', '--name-only', 'HEAD'), ...git('diff', '--name-only', '--cached'),
      ...git('ls-files', '--others', '--exclude-standard')]
    : [];
  const committed = base ? git('diff', '--name-only', `${git('merge-base', base, 'HEAD')[0]}..HEAD`) : [];
  return uniq([...committed, ...local]).filter((f) => !IGNORED.test(f)).sort();
}

/// Partition unformatted files into newly broken (`bad`) vs already unformatted at [ref] (`skipped`).
export function filterPreexistingUnformatted(files, { ref = 'HEAD', runCmd = spawnSync } = {}) {
  const bad = [], skipped = [];
  for (const file of files) {
    const show = runCmd('git', ['show', `${ref}:${file}`], { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 28 });
    if (show.status !== 0) {
      bad.push(file);
      continue;
    }
    const fmt = runCmd('dart', ['format', '--output=none', '--set-exit-if-changed', '--stdin-name', file],
      { cwd: ROOT, input: show.stdout, encoding: 'utf8' });
    if (fmt.status !== 0) skipped.push(file);
    else bad.push(file);
  }
  return { bad, skipped };
}

const portOpen = (port) => new Promise((ok) => {
  const s = connect(port, '127.0.0.1');
  s.once('connect', () => { s.destroy(); ok(true); });
  s.once('error', () => ok(false));
});

/// The commands --run executes, in order: [name, argv, env?].
export function stepsFor(plan, { base = null, browser = false, rulesWarm = false, skipRules = false } = {}) {
  const H = 'tools/qa/heavy.sh';
  const flutter = (files, tags) => [H, 'flutter', 'test', '--timeout', '60s',
    ...(tags.length ? ['--exclude-tags', tags.join(',')] : []), ...files];
  const s = [];
  if (plan.flowCheck) s.push(['flow check', ['node', 'tools/flows/check.mjs', ...(base ? ['--base', base] : [])]]);
  if (plan.dartFormatCheck.length) s.push(['format', ['dart', 'format', '--output=none', '--set-exit-if-changed', ...plan.dartFormatCheck]]);
  if (plan.dartFull) s.push(['dart tests (full)', flutter([], plan.dartExcludeTags)]);
  else if (plan.dartTests.length) s.push(['dart tests', flutter(plan.dartTests, plan.dartExcludeTags)]);
  if (plan.journeyTests.length) {
    s.push(['journeys', flutter(plan.journeyTests, []), plan.replayRules ? { RECORD_WRITES: '1' } : undefined]);
  }
  // Queues on the emulator lane: it binds 8085 unless the rules tests' emulator already holds it.
  if (plan.replayRules) s.push(['rules replay', [H, 'node', 'tools/flows/replay_rules.mjs'], { POINTER_LANE: 'emu' }]);
  if (plan.rulesTests && !skipRules) {
    s.push(['rules build', ['node', 'tools/rules/build.mjs', '--check']]);
    // The word "emulators" puts the cold run on heavy.sh's emu lane.
    s.push(['rules tests', rulesWarm ? [H, 'npm', '--prefix', 'test/rules', 'run', 'test:warm']
      : [H, 'firebase', 'emulators:exec', '--only', 'firestore', '--project', 'demo-pointer', 'npm --prefix test/rules run test:warm']]);
  }
  if (plan.workerTests) s.push(['worker tests', [H, 'npm', '--prefix', 'server', 'test']]);
  if (browser && plan.crawlerRoutes.length) {
    s.push(['crawler', [H, 'npx', '--prefix', 'tools/e2e', 'playwright', 'test', '-c', 'tools/e2e/crawler.config.mjs'],
      { CRAWL_ROUTES: plan.crawlerRoutes.join(',') }]);
  }
  return s;
}

// step name -> [phase, chain]. Chains of a phase run at once, the steps of a chain one after the other:
// the Dart tests, journeys and the replay of the writes they recorded share the `compute` chain (the
// replay itself runs on the emu lane, POINTER_LANE: 'emu'), alongside the rules build and tests chain;
// the crawler last.
const PHASE_OF = {
  'flow check': [0, 'flow check'], format: [0, 'format'], 'worker tests': [0, 'worker tests'],
  'dart tests (full)': [1, 'compute'], 'dart tests': [1, 'compute'], journeys: [1, 'compute'], 'rules replay': [1, 'compute'],
  'rules build': [1, 'emu'], 'rules tests': [1, 'emu'],
  crawler: [2, 'crawler'],
};

/// [steps] (stepsFor) as ordered phases of concurrent chains: [[[step, ...], ...], ...]. Empty phases dropped.
export function groupPhases(steps) {
  const phases = [new Map(), new Map(), new Map()];
  for (const st of steps) {
    const [p, chain] = PHASE_OF[st[0]] ?? [2, st[0]];
    (phases[p].get(chain) ?? phases[p].set(chain, []).get(chain)).push(st);
  }
  return phases.map((m) => [...m.values()]).filter((p) => p.length);
}

/// format exits 1 on any unformatted file; only files this change broke count, not ones already
/// unformatted at [ref].
function formatOk(r, ref, log) {
  if (r.status === 0) return true;
  const changed = [...(r.stdout ?? '').matchAll(/^Changed (.+)$/gm)].map((m) => m[1]);
  if (!changed.length) return false;
  const { bad, skipped } = filterPreexistingUnformatted(changed, { ref });
  if (skipped.length) log(`smart: format skipped ${skipped.length} file(s) already unformatted at ${ref}: ${skipped.join(', ')}`);
  return bad.length === 0;
}

/// Runs argv; resolves { status, out (stdout and stderr as they came), stdout }.
const spawnBuffered = (argv, env) => new Promise((done) => {
  let out = '', stdout = '', settled = false;
  const end = (status) => { if (!settled) { settled = true; done({ status, out, stdout }); } };
  const c = spawn(argv[0], argv.slice(1), { cwd: ROOT, env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
  c.stdout.on('data', (d) => { out += d; stdout += d; });
  c.stderr.on('data', (d) => { out += d; });
  c.on('error', (e) => { out += `${e.message}\n`; end(null); });
  c.on('close', (status) => end(status));
});

/// Runs [steps]: by groupPhases, or one by one with [serial]. Exit code 1 when a step failed.
export async function runSteps(steps, { formatBaseRef = 'HEAD', serial = false, log = console.log } = {}) {
  const failed = new Set();
  const one = async ([name, argv, env]) => {
    if (name === 'crawler' && !existsSync(join(ROOT, 'tools/e2e/crawler.config.mjs'))) {
      log('smart: crawler skipped: tools/e2e/crawler.config.mjs is not in this tree yet');
      return;
    }
    // Journeys append to the recording: start it fresh so the replay sees only this run.
    if (env?.RECORD_WRITES) rmSync(join(ROOT, 'build/qa/recorded_writes.jsonl'), { force: true });
    const r = await spawnBuffered(argv, env);
    const notes = [];
    const ok = name === 'format' ? formatOk(r, formatBaseRef, (l) => notes.push(l)) : r.status === 0;
    log([`smart: ${name}: ${argv.join(' ')}`, r.out.trimEnd(), ...notes, `smart: ${name}: ${ok ? 'ok' : 'FAILED'}`].filter(Boolean).join('\n'));
    if (!ok) failed.add(name);
  };
  const phases = serial ? steps.map((st) => [[st]]) : groupPhases(steps);
  for (const phase of phases) await Promise.all(phase.map(async (chain) => { for (const st of chain) await one(st); }));
  const names = steps.map((st) => st[0]).filter((n) => failed.has(n));
  log(names.length ? `smart: FAILED ${names.join(', ')}` : `smart: ok (${steps.length} step(s))`);
  return names.length ? 1 : 0;
}

async function main(argv) {
  const at = argv.indexOf('--base');
  const explicitBase = at >= 0;
  const base = argv.includes('--local') ? null : explicitBase ? argv[at + 1] : 'origin/pointer-dev';
  const includeLocal = !explicitBase;
  const browser = argv.includes('--browser');
  const reg = loadToml(join(ROOT, REGISTRY));
  const journeysDir = join(ROOT, 'test/journeys');
  const journeyFiles = existsSync(journeysDir)
    ? readdirSync(journeysDir).map((n) => `test/journeys/${n}`).filter((f) => JOURNEY_RE.test(f)) : undefined;
  const plan = planChecks({
    changedFiles: changedFiles({ base, includeLocal }),
    flows: reg.flows ?? [],
    importEdges: buildImportEdges(),
    forceBrowser: browser,
    journeyFiles,
    legacy: config('repo.legacy'),
  });
  // Deleted files cannot be formatted or tested.
  plan.dartFormatCheck = plan.dartFormatCheck.filter((f) => existsSync(join(ROOT, f)));
  if (!argv.includes('--run') || argv.includes('--dry-run')) {
    console.log(argv.includes('--json') ? JSON.stringify(plan, null, 2) : renderPlan(plan));
    return 0;
  }
  console.log(renderPlan(plan));
  const formatBaseRef = base ? git('merge-base', base, 'HEAD')[0] : 'HEAD';
  const steps = stepsFor(plan, { base, browser, rulesWarm: await portOpen(8085), skipRules: argv.includes('--skip-rules') });
  return runSteps(steps, { formatBaseRef, serial: argv.includes('--serial') });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main(process.argv.slice(2)).then((c) => process.exit(c), (e) => {
    console.error(`smart: ${e.message}`);
    process.exit(2);
  });
}

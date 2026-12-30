#!/usr/bin/env node
// Self-sufficient browser runner: builds the emulator web app only when its sources changed
// (build/web/.src_hash), builds the seed snapshots when missing, reuses warm Auth/Firestore emulators
// (9099/8085) or starts them with `firebase emulators:exec`, seeds, then runs the crawler or the golden
// journeys. Heavy steps go through tools/qa/heavy.sh.
// Usage (repo root): node tools/e2e/smart_run.mjs [--crawler [--routes /calendar,/stats] | --golden] [--dry-run]
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { join, relative } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const ROOT = fileURLToPath(new URL('../..', import.meta.url));
export const HASH_FILE = 'build/web/.src_hash';
export const SNAPSHOT = 'tools/test_env/out/student_full.json';
export const SOURCES = ['lib', 'web', 'assets', 'pubspec.lock', 'pubspec.yaml'];
export const BUILD_DEFINES = ['--dart-define=POINTER_ENV=emulator', '--dart-define=POINTER_EMULATOR_HOST=127.0.0.1'];
const H = 'tools/qa/heavy.sh';

const walk = (abs) => {
  if (!existsSync(abs)) return [];
  if (statSync(abs).isFile()) return [abs];
  return readdirSync(abs, { withFileTypes: true }).filter((e) => !e.name.startsWith('.'))
    .flatMap((e) => walk(join(abs, e.name)));
};

/// sha256 over every source file's path and bytes, plus the build defines (a live.sh build with other
/// defines is not fresh for these specs).
export function sourceHash(root = ROOT, sources = SOURCES, defines = BUILD_DEFINES) {
  const h = createHash('sha256');
  h.update(defines.join(' '));
  for (const f of sources.flatMap((s) => walk(join(root, s))).sort()) {
    h.update(`\0${relative(root, f)}\0`);
    h.update(readFileSync(f));
  }
  return h.digest('hex');
}

export function buildIsFresh(root = ROOT, hash = sourceHash(root)) {
  const file = join(root, HASH_FILE);
  return existsSync(join(root, 'build/web/index.html')) && existsSync(file) && readFileSync(file, 'utf8').trim() === hash;
}

async function up(url) {
  try { await fetch(url, { signal: AbortSignal.timeout(1500) }); return true; } catch { return false; }
}
export const emulatorsWarm = async () => (await up('http://127.0.0.1:9099/')) && (await up('http://127.0.0.1:8085/'));

/// The browser command for [opts] (runs in the repo root, inside the emulators).
export function browserCommand({ crawler, golden, routes }) {
  const seed = 'node tools/test_env/seed.mjs';
  if (crawler) return `${seed} && cd tools/e2e && ${routes ? `CRAWL_ROUTES='${routes}' ` : ''}npx playwright test -c crawler.config.mjs`;
  if (golden) return `${seed} && cd tools/e2e && E2E_WORKERS=1 npx playwright test specs/golden.spec.mjs`;
  return `${seed} && cd tools/e2e && npx playwright test`;
}

/// [[label, argv]] in order, from what is already there.
export function planSteps({ fresh, snapshot, warm, command }) {
  const steps = [];
  if (!fresh) steps.push(['build web', [H, 'flutter', 'build', 'web', '--profile', ...BUILD_DEFINES]]);
  if (!snapshot) steps.push(['seed snapshots', [H, 'env', 'POINTER_SEED=1', 'flutter', 'test', '--timeout', '60s', '--no-pub', 'tools/test_env/build_snapshots_test.dart']]);
  steps.push(warm
    ? ['browser (warm emulators)', [H, 'sh', '-c', command]]
    : ['browser (emulators:exec)', [H, 'firebase', 'emulators:exec', '--only', 'auth,firestore', '--project', 'demo-pointer', command]]);
  return steps;
}

async function main(args) {
  const val = (f) => { const i = args.indexOf(f); return i >= 0 ? args[i + 1] : undefined; };
  const opts = { crawler: args.includes('--crawler') || Boolean(val('--routes')), golden: args.includes('--golden'), routes: val('--routes') };
  const hash = sourceHash();
  const state = { fresh: buildIsFresh(ROOT, hash), snapshot: existsSync(join(ROOT, SNAPSHOT)), warm: await emulatorsWarm(), command: browserCommand(opts) };
  const steps = planSteps(state);
  console.log(`smart_run: build ${state.fresh ? 'fresh (skipped)' : 'stale'}, snapshots ${state.snapshot ? 'present' : 'missing'}, emulators ${state.warm ? 'warm (reused)' : 'cold'}`);
  for (const [label, argv] of steps) console.log(`  ${label}: ${argv.join(' ')}`);
  if (args.includes('--dry-run')) return 0;
  for (const [label, argv] of steps) {
    const r = spawnSync(argv[0], argv.slice(1), { cwd: ROOT, stdio: 'inherit' });
    if (r.status !== 0) { console.error(`smart_run: ${label} failed (exit ${r.status})`); return r.status || 1; }
    if (label === 'build web') writeFileSync(join(ROOT, HASH_FILE), `${hash}\n`);
  }
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).then((c) => { process.exitCode = c; }, (e) => { console.error(e); process.exitCode = 1; });
}

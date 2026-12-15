// Environment doctor: `node tools/qa/doctor.mjs [--fix] [--brief]`.
// Checks the toolchain against pointer.toml [toolchain], the emulator JARs, Playwright
// Chromium, origin/master and core.hooksPath, then says which tiers can run here.
// --fix sets `git config core.hooksPath .githooks` and nothing else; --brief (SessionStart) does the same when it is unset.
// ~/.config unwritable: prints `export XDG_CONFIG_HOME=/tmp` (never sets it).
import { execFileSync } from 'node:child_process';
import { readFileSync, readdirSync, accessSync, constants } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');

// ---- parsing (pure) ----
export function parseVersion(tool, out) {
  const s = String(out ?? '');
  const m = {
    flutter: /Flutter\s+(\d+\.\d+\.\d+)/,
    dart: /Dart SDK version:\s*(\d+\.\d+\.\d+)/,
    node: /v?(\d+\.\d+\.\d+)/,
    java: /version\s+"(\d+(?:\.\d+)*)/,
    firebase: /(\d+\.\d+\.\d+)/,
  }[tool];
  return m?.exec(s)?.[1] ?? null;
}
export function parseToolchain(toml) { // the [toolchain] table of pointer.toml
  const sec = /^\[toolchain\]\s*$([\s\S]*?)(?=^\[|(?![\s\S]))/m.exec(toml)?.[1] ?? '';
  const get = (k) => new RegExp(`^${k}\\s*=\\s*"([^"]+)"`, 'm').exec(sec)?.[1] ?? null;
  return { flutter: get('flutter'), java: get('java'), node: get('node') };
}

// ---- checks: env = {run(cmd,args)->string|null, exists(path)->bool, glob(dir,re)->bool, writable(path)->bool, home} ----
export function runChecks(env, want) {
  const rows = [];
  const add = (name, ok, detail, fix = '') => rows.push({ name, ok, detail, fix });
  const major = (v) => v?.split('.')[0];
  const tool = (name, cmd, args, wantVer, exact) => {
    const v = parseVersion(name, env.run(cmd, args));
    if (!v) return add(name, false, 'not found', `install ${name}`);
    const okv = !wantVer || (exact ? v === wantVer : major(v) === major(wantVer));
    add(name, okv, okv ? v : `${v}, want ${wantVer}`, okv ? '' : `install ${name} ${wantVer}`);
  };
  tool('flutter', 'flutter', ['--version'], want.flutter, true);
  tool('dart', 'dart', ['--version']);
  tool('node', 'node', ['--version'], want.node, false);
  tool('java', 'java', ['-version'], want.java, false);
  tool('firebase', 'firebase', ['--version']);
  const jars = env.glob(join(env.home, '.cache/firebase/emulators'), /\.jar$/);
  add('emulator-jars', jars, jars ? 'cached' : 'missing', 'run `firebase emulators:exec --only firestore true` once');
  const pw = ['.cache', 'Library/Caches'].some((d) => env.glob(join(env.home, d, 'ms-playwright'), /^chromium/)); // Linux, macOS
  add('playwright-chromium', pw, pw ? 'cached' : 'missing', 'cd tools/e2e && npx playwright install chromium');
  const om = env.run('git', ['rev-parse', '--verify', '-q', 'origin/master']) !== null;
  add('origin/master', om, om ? 'present' : 'missing', 'git fetch origin master');
  const hp = (env.run('git', ['config', 'core.hooksPath']) ?? '').trim();
  add('hooksPath', hp === '.githooks', hp || 'unset', 'git config core.hooksPath .githooks (or run with --fix)');
  const cfgOk = env.writable(join(env.home, '.config'));
  add('~/.config', cfgOk, cfgOk ? 'writable' : 'not writable', 'export XDG_CONFIG_HOME=/tmp');
  return rows;
}

export function capabilities(rows) {
  const ok = Object.fromEntries(rows.map((r) => [r.name, r.ok]));
  const need = {
    'T0-dart': ['flutter', 'dart'],
    'T0-node': ['node'],
    'T1-rules': ['node', 'java', 'firebase', 'emulator-jars'],
    T2: ['node', 'java', 'firebase', 'emulator-jars', 'flutter', 'origin/master'],
    T3: ['node', 'java', 'firebase', 'emulator-jars', 'flutter', 'playwright-chromium'],
    T4: ['node', 'java', 'firebase', 'emulator-jars', 'flutter', 'playwright-chromium', 'origin/master'],
  };
  return Object.entries(need).map(([tier, deps]) => {
    const missing = deps.filter((d) => !ok[d]);
    return { tier, ok: !missing.length, reason: missing.length ? `needs ${missing.join(', ')}` : '' };
  });
}

// SessionStart: when core.hooksPath is unset, set it so agent sessions always have the hooks. Returns the line to print, or null.
export function ensureHooks(env, set) {
  if ((env.run('git', ['config', 'core.hooksPath']) ?? '').trim()) return null;
  set();
  return 'doctor: core.hooksPath was unset; set it to .githooks.';
}

export function brief(rows, caps) {
  const bad = rows.filter((r) => !r.ok && r.name !== '~/.config');
  const cant = caps.filter((c) => !c.ok).map((c) => c.tier);
  const tail = rows.some((r) => r.name === '~/.config' && !r.ok) ? ' export XDG_CONFIG_HOME=/tmp' : '';
  if (!bad.length) return `doctor: ok, all tiers can run here.${tail}`;
  return `doctor: ${bad.map((r) => `${r.name} (${r.detail})`).join('; ')}.${cant.length ? ` Cannot run: ${cant.join(', ')}.` : ''}${tail} See: node tools/qa/doctor.mjs`;
}

export function table(rows, caps) {
  const out = ['CHECK                 RESULT  DETAIL'];
  for (const r of rows) out.push(`${r.name.padEnd(21)} ${(r.ok ? 'ok' : 'FAIL').padEnd(7)} ${r.detail}${r.ok || !r.fix ? '' : `  -> ${r.fix}`}`);
  out.push('', 'TIER      CAN RUN  REASON');
  for (const c of caps) out.push(`${c.tier.padEnd(9)} ${(c.ok ? 'yes' : 'no').padEnd(8) } ${c.reason}`);
  if (rows.some((r) => r.name === '~/.config' && !r.ok)) out.push('', 'export XDG_CONFIG_HOME=/tmp');
  return out.join('\n');
}

// ---- real environment ----
const realEnv = () => ({
  home: homedir(),
  run(cmd, args) {
    try { return execFileSync(cmd, args, { cwd: ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }); }
    catch (e) { return e.status != null && e.stderr && cmd === 'java' ? e.stderr : null; }
  },
  exists(p) { try { accessSync(p); return true; } catch { return false; } },
  glob(dir, re) { try { return readdirSync(dir).some((f) => re.test(f)); } catch { return false; } },
  writable(p) { try { accessSync(p, constants.W_OK); return true; } catch { return false; } },
});

// java -version prints to stderr and exits 0, so execFileSync drops it: capture both.
function runBoth(cmd, args) {
  try {
    const r = execFileSync('sh', ['-c', '"$@" 2>&1', 'sh', cmd, ...args], { cwd: ROOT, encoding: 'utf8' });
    return r;
  } catch { return null; }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const env = { ...realEnv(), run: runBoth };
  let want;
  try { want = parseToolchain(readFileSync(join(ROOT, 'pointer.toml'), 'utf8')); } catch { want = {}; }
  if (args.includes('--fix')) {
    execFileSync('git', ['config', 'core.hooksPath', '.githooks'], { cwd: ROOT });
    console.log('--fix: set git config core.hooksPath to .githooks (the only thing --fix changes).');
  }
  if (args.includes('--brief')) {
    const msg = ensureHooks(env, () => execFileSync('git', ['config', 'core.hooksPath', '.githooks'], { cwd: ROOT }));
    if (msg) console.log(msg);
  }
  const rows = runChecks(env, want);
  const caps = capabilities(rows);
  console.log(args.includes('--brief') ? brief(rows, caps) : table(rows, caps));
  // Informational: never fails a session or a CI step.
}

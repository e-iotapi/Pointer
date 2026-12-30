#!/usr/bin/env node
// Flow registry gate: contracts/flows.toml covers every route and feature folder, flows co-change with
// their code, and journey tests / e2e specs are not fake.
// Usage (repo root): node tools/flows/check.mjs [--base <ref>] [--staged] [--message-file <f>] [--matrix]
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { lines, matches, sh } from '../fresh/common.mjs';

export const REGISTRY = 'contracts/flows.toml';
export const CONTRACT = 'test/app/route_contract.txt';
export const ACCOUNTS = 'test_env/accounts.json';
export const JOURNEYS = ['home_cgpa', 'marks', 'calendar', 'reviews', 'resources_contribute', 'admin_controls', 'setup_settings']
  .map((n) => `test/journeys/${n}_journey_test.dart`);
// Any journey file may be registered, so agents can add new flows without editing this script.
export const JOURNEY_RE = /^test\/journeys\/[a-z0-9_]+_test\.dart$/;
// Pre-existing P0 skips tracked in ratchet.toml skipped_tests (debt: QUOTA-12); everything else is linted.
export const E2E_SKIP_EXEMPT = new Set(['tools/e2e/specs/perf.spec.mjs', 'tools/e2e/specs/quota.spec.mjs']);

const TRAILER_RE = /^Flow-Unaffected:[ \t]*(\S+)[ \t]+(\S.{9,})$/gm;
const INTERACTION_RE = /\b(?:tap|tapText|tapKey|enterText|drag|step|go|reload|runFuzz|execute)\s*\(/;
const ASSERTION_RE = /\b(?:expect|expectVisible|expectAbsent|expectRoute)\s*\(/;
const DART_SKIP_RE = /\bskip\s*:(?!\s*false\b)/;
const E2E_BANNED = [
  [/if\s*\(\s*await\b[^)]*\.isVisible\(/, 'silent skip: if (await ….isVisible(…)) hides a missing control; assert it instead'],
  [/\.skip\(/, '.skip( is not allowed'],
  [/\bxit\(/, 'xit( is not allowed'],
  [/\bxtest\(/, 'xtest( is not allowed'],
];

export const loadToml = (path) =>
  JSON.parse(sh('python3', ['-c', 'import sys,tomllib,json;print(json.dumps(tomllib.load(open(sys.argv[1],"rb"))))', path]));
export const parseRoutes = (text) => lines(text).map((l) => l.trim()).filter((l) => l && !l.startsWith('#'));
// Drops // comments (outside strings is good enough for test sources) so a commented-out call does not count.
const code = (t) => t.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:'"])\/\/.*$/gm, '$1');
const isStrArr = (a) => Array.isArray(a) && a.length > 0 && a.every((x) => typeof x === 'string' && x);

// a) Schema. accountKeys: Set of test_env/accounts.json keys. root: where journey files must exist (null skips).
export function checkSchema(reg, { accountKeys, root = null } = {}) {
  const p = [], ids = new Set();
  const flows = reg.flows;
  if (!Array.isArray(flows) || !flows.length) return [`${REGISTRY}: no [[flows]]`];
  for (const [kind, list] of [['redirects', reg.redirects || []], ['redirect_aliases', reg.redirect_aliases || []]])
    list.forEach((r, i) => {
      for (const k of ['from', 'to', 'reason']) if (typeof r[k] !== 'string' || !r[k]) p.push(`${REGISTRY}: [[${kind}]] #${i + 1} needs a non-empty ${k}`);
    });
  flows.forEach((f, i) => {
    const at = `${REGISTRY}: flow ${f.id ? `'${f.id}'` : `#${i + 1}`}`;
    if (typeof f.id !== 'string' || !/^[a-z0-9][a-z0-9-]*$/.test(f.id)) p.push(`${at}: id must be a lowercase slug`);
    else if (ids.has(f.id)) p.push(`${at}: duplicate id`);
    else ids.add(f.id);
    if (typeof f.title !== 'string' || !f.title.trim()) p.push(`${at}: title is empty`);
    if (!isStrArr(f.covers)) p.push(`${at}: covers must be a non-empty array of globs`);
    else for (const g of f.covers) if (!g.startsWith('lib/')) p.push(`${at}: cover '${g}' is not under lib/`);
    if (!isStrArr(f.routes)) p.push(`${at}: routes must be a non-empty array`);
    if (typeof f.journey !== 'string' || !JOURNEY_RE.test(f.journey)) p.push(`${at}: journey '${f.journey}' must match test/journeys/<name>_test.dart`);
    else if (root && !existsSync(join(root, f.journey))) p.push(`${at}: journey ${f.journey} does not exist`);
    if (typeof f.browser !== 'string' || !(f.browser === 'auto' || /^tools\/e2e\/specs\/.+\.spec\.mjs$/.test(f.browser)))
      p.push(`${at}: browser must be "auto" or a tools/e2e/specs/*.spec.mjs path`);
    else if (root && f.browser !== 'auto' && !existsSync(join(root, f.browser))) p.push(`${at}: browser spec ${f.browser} does not exist`);
    if (typeof f.replays_writes !== 'boolean') p.push(`${at}: replays_writes must be true or false`);
    if (!isStrArr(f.personas)) p.push(`${at}: personas must be a non-empty array`);
    const denied = f.denied_personas ?? [];
    if (!Array.isArray(denied)) p.push(`${at}: denied_personas must be an array`);
    for (const k of [...(Array.isArray(f.personas) ? f.personas : []), ...(Array.isArray(denied) ? denied : [])])
      if (accountKeys && !accountKeys.has(k)) p.push(`${at}: persona '${k}' is not a key in ${ACCOUNTS}`);
    for (const k of Array.isArray(denied) ? denied : [])
      if (Array.isArray(f.personas) && f.personas.includes(k)) p.push(`${at}: '${k}' is both allowed and denied`);
  });
  return p;
}

// b) Every contract route is claimed by a flow or [[redirects]]; nothing claimed that is not in the contract.
export function checkRoutes(reg, contract) {
  const p = [], want = new Set(contract), claimed = new Set();
  for (const f of reg.flows || []) for (const r of f.routes || []) {
    if (!want.has(r)) p.push(`${REGISTRY}: flow '${f.id}' lists stale route ${r} (not in ${CONTRACT})`);
    claimed.add(r);
  }
  for (const r of reg.redirects || []) {
    if (!want.has(r.from)) p.push(`${REGISTRY}: [[redirects]] from ${r.from} is not in ${CONTRACT} (use [[redirect_aliases]])`);
    claimed.add(r.from);
  }
  for (const r of reg.redirect_aliases || [])
    if (want.has(r.from)) p.push(`${REGISTRY}: [[redirect_aliases]] from ${r.from} is a contract route; use [[redirects]] or a flow`);
  for (const r of contract) if (!claimed.has(r)) p.push(`${REGISTRY}: route ${r} is not covered by any flow or [[redirects]]`);
  return p;
}

// c) files: repo-relative paths. Every lib/features/<dir>/ and every lib/admin/**.dart must match a cover.
export function checkFolders(reg, files) {
  const covers = (reg.flows || []).flatMap((f) => (Array.isArray(f.covers) ? f.covers : []));
  const p = [], dirs = new Map();
  for (const f of files) {
    const m = f.match(/^lib\/features\/([^/]+)\//);
    if (m) dirs.set(m[1], (dirs.get(m[1]) || false) || matches(covers, f));
    else if (/^lib\/admin\/.+\.dart$/.test(f) && !matches(covers, f)) p.push(`${REGISTRY}: ${f} is not covered by any flow`);
  }
  for (const [d, ok] of dirs) if (!ok) p.push(`${REGISTRY}: lib/features/${d}/ is not covered by any flow`);
  return p.sort();
}

// Map of flow id (or 'all') -> reason, from Flow-Unaffected trailers.
export function unaffected(messages = '') {
  const out = new Map();
  for (const m of messages.matchAll(TRAILER_RE)) out.set(m[1], m[2].trim());
  return out;
}

// d) A changed file under a flow's covers needs the registry or that flow's journey in the diff, or a trailer.
export function checkCoChange({ changedFiles = [], flows = [], messages = '' }) {
  const changed = new Set(changedFiles), skip = unaffected(messages), p = [];
  if (changed.has(REGISTRY) || skip.has('all')) return p;
  for (const f of flows) {
    if (changed.has(f.journey) || skip.has(f.id) || !Array.isArray(f.covers)) continue;
    const hit = changedFiles.filter((x) => matches(f.covers, x));
    if (hit.length) p.push(`flow '${f.id}' covers changed ${hit.slice(0, 3).join(', ')}${hit.length > 3 ? ` (+${hit.length - 3})` : ''}: change ${f.journey} or ${REGISTRY}, or add "Flow-Unaffected: ${f.id} <reason, 10+ chars>" to a commit message`);
  }
  return p;
}

// e) Anti-fake-test lint.
export function lintJourney(path, text) {
  const c = code(text), p = [];
  if (!INTERACTION_RE.test(c)) p.push(`${path}: no interaction (tap/tapText/tapKey/enterText/drag/step/go/reload/runFuzz/execute)`);
  if (!ASSERTION_RE.test(c)) p.push(`${path}: no assertion (expect/expectVisible/expectAbsent/expectRoute)`);
  if (DART_SKIP_RE.test(c)) p.push(`${path}: skip: is not allowed in a journey`);
  return p;
}
export function lintE2eSpec(path, text) {
  const c = code(text);
  return E2E_BANNED.filter(([re, why]) => re.test(c) && !(E2E_SKIP_EXEMPT.has(path) && why.startsWith('.skip(')))
    .map(([, why]) => `${path}: ${why}`);
}
const listDir = (root, dir, re) => (existsSync(join(root, dir)) ? readdirSync(join(root, dir)) : [])
  .filter((n) => re.test(n) && statSync(join(root, dir, n)).isFile()).map((n) => `${dir}/${n}`).sort();
export function lintTests(root) {
  const read = (f) => readFileSync(join(root, f), 'utf8');
  return [
    ...listDir(root, 'test/journeys', /_test\.dart$/).flatMap((f) => lintJourney(f, read(f))),
    ...listDir(root, 'tools/e2e/specs', /\.spec\.mjs$/).flatMap((f) => lintE2eSpec(f, read(f))),
  ];
}

// f) Markdown table of the registry.
export function renderMatrix(reg) {
  const esc = (s) => String(s).replace(/\|/g, '\\|');
  const rows = (reg.flows || []).map((f) => `| ${esc(f.id)} | ${f.routes.length}: ${esc(f.routes.join(', '))} | ${esc(f.journey)} | ${esc(f.browser)} | ${f.replays_writes} | ${esc(f.personas.join(', '))}${f.denied_personas?.length ? ` (denied: ${esc(f.denied_personas.join(', '))})` : ''} |`);
  return ['| flow | routes | journey | browser | replays_writes | personas |', '|---|---|---|---|---|---|', ...rows].join('\n') + '\n';
}

const walk = (root, dir) => !existsSync(join(root, dir)) ? [] : readdirSync(join(root, dir), { withFileTypes: true })
  .flatMap((e) => (e.isDirectory() ? walk(root, `${dir}/${e.name}`) : [`${dir}/${e.name}`]));

// Static checks a–c and e over a tree. Returns problems.
export function checkTree(root) {
  const reg = loadToml(join(root, REGISTRY));
  const accounts = JSON.parse(readFileSync(join(root, ACCOUNTS), 'utf8')).accounts.map((a) => a.key);
  return [
    ...checkSchema(reg, { accountKeys: new Set(accounts), root }),
    ...checkRoutes(reg, parseRoutes(readFileSync(join(root, CONTRACT), 'utf8'))),
    ...checkFolders(reg, [...walk(root, 'lib/features'), ...walk(root, 'lib/admin')]),
    ...lintTests(root),
  ];
}

function main(args) {
  const val = (flag) => { const i = args.indexOf(flag); return i >= 0 ? args[i + 1] : undefined; };
  if (args.includes('--matrix')) { process.stdout.write(renderMatrix(loadToml(REGISTRY))); return 0; }
  const problems = checkTree('.');
  const base = val('--base');
  if (base || args.includes('--staged')) {
    let changedFiles, messages = '';
    if (args.includes('--staged')) changedFiles = lines(sh('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMRD']));
    else {
      let ref = base;
      try { ref = sh('git', ['merge-base', base, 'HEAD']).trim(); } catch { /* unrelated history: diff the ref itself */ }
      changedFiles = [...new Set([...lines(sh('git', ['diff', '--name-only', '--diff-filter=ACMRD', ref])),
        ...lines(sh('git', ['ls-files', '--others', '--exclude-standard']))])];
      try { messages = sh('git', ['log', '--format=%B', `${ref}..HEAD`]); } catch { messages = ''; }
    }
    const mf = val('--message-file');
    if (mf) messages += `\n${readFileSync(mf, 'utf8')}`;
    problems.push(...checkCoChange({ changedFiles, flows: loadToml(REGISTRY).flows, messages }));
  }
  for (const p of problems) console.error(p);
  if (!problems.length) console.log('flows check: OK');
  return problems.length ? 1 : 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) process.exitCode = main(process.argv.slice(2));

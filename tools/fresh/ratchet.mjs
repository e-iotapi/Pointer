#!/usr/bin/env node
// Ratchet: test counts must not drop; debt counts must not rise. Baseline: ratchet.toml [ratchet].
// Usage (repo root): node tools/fresh/ratchet.mjs [--print] [--base <ref>]
//   --print    today's counts as TOML
//   --base     also fail if ratchet.toml loosens any baseline vs <ref>'s copy (a count raised, a test count
//              lowered, an analyzer entry added or raised), unless pointer.toml [test_ratchet] allows it
//              (allow_removed ids for test counts; allow_loosen = { key = amount } for any key).
import { pathToFileURL } from 'node:url';
import { sh, tracked, read, config } from './common.mjs';
import { buildInventory } from '../state/inventory.mjs';

export const TEST_KEYS = ['dart_tests', 'dart_groups', 'rules_tests'];  // must not drop
export const DEBT_KEYS = ['feature_to_admin', 'admin_to_feature', 'feature_to_feature', 'non_core_hive_files',
  'script_dart_importers', 'cycles', 'largest_scc', 'skipped_tests', 'ignore_comments', 'analyzer_baseline_total'];  // must not rise

const n = (text, re) => (text.match(re) || []).length;
const code = (t) => t.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, '')).split('\n').filter((l) => !/^\s*\/\//.test(l)).join('\n');
const SKIP = new RegExp(['\\bskip\\s*:\\s*(?!false\\b|null\\b|\\s)', '\\.skip\\(', '\\bx(?:it|test)\\('].join('|'), 'g');

// srcs: Map path -> text of tracked files. Returns the counts that do not need the import graph.
export function countFiles(srcs, baseline) {
  const c = { dart_tests: 0, dart_groups: 0, rules_tests: 0, skipped_tests: 0, ignore_comments: 0 };
  for (const [f, t] of srcs) {
    if (/^test\/.*_test\.dart$/.test(f)) { c.dart_tests += n(code(t), /(?<![\w.$])(?:testWidgets|test)\(/g); c.dart_groups += n(code(t), /(?<![\w.$])group\(/g); }
    if (/^test\/rules\/.*\.(mjs|js|ts)$/.test(f) && !/node_modules/.test(f)) c.rules_tests += n(code(t), /(?<![\w.$])(?:it|test)\(/g);
    if (/^(test|server\/test|tools)\/.*(_test\.dart|\.test\.(mjs|js|ts)|\.spec\.(mjs|js|ts))$|^test\/rules\//.test(f)) c.skipped_tests += n(code(t), SKIP);
    if (/^lib\/.*\.dart$/.test(f)) c.ignore_comments += n(t, /\/\/\s*ignore(?:_for_file)?:/g);
  }
  c.analyzer_baseline_total = baseline.reduce((s, b) => s + b.count, 0);
  return c;
}

export function counts() {
  const inv = buildInventory({ remote: false });
  const files = tracked().filter((f) => /\.(dart|mjs|js|ts)$/.test(f) && !f.includes('node_modules'));
  const c = countFiles(new Map(files.map((f) => [f, read(f)])), config('analyzer.baseline'));
  const s = inv.dart_summary;
  return { ...c, feature_to_admin: s.edges.feature_to_admin, admin_to_feature: s.edges.admin_to_feature,
    feature_to_feature: s.edges.feature_to_other_feature, non_core_hive_files: s.non_core_hive.files,
    script_dart_importers: s.imports_script_dart.files, cycles: s.sccs.length, largest_scc: s.largest_scc };
}

// Returns {problems, notes}. A test count may fall by at most the number of ids in allowRemoved.
export function compare(now, base, allowRemoved = []) {
  const problems = [], notes = [];
  for (const k of [...TEST_KEYS, ...DEBT_KEYS]) {
    if (base[k] === undefined) { problems.push(`ratchet.toml:1: [ratchet].${k} has no baseline (today ${now[k]})`); continue; }
    const test = TEST_KEYS.includes(k);
    const slack = test ? allowRemoved.length : 0;
    if (test ? now[k] < base[k] - slack : now[k] > base[k]) problems.push(`ratchet.toml:1: ratchet ${k} is ${now[k]}, baseline ${base[k]} (${test ? 'tests were removed' : 'it went up'})`);
    else if (test ? now[k] > base[k] : now[k] < base[k]) notes.push(`note: ${k} is ${now[k]}, baseline ${base[k]}: ${test ? 'raise' : 'lower'} [ratchet].${k} in ratchet.toml`);
  }
  return { problems, notes };
}

const toml = (text) => JSON.parse(sh('python3', ['-c', 'import sys,tomllib,json;print(json.dumps(tomllib.loads(sys.stdin.read())))'], text));

// base, cur: parsed ratchet.toml ({ratchet, analyzer}). allow: pointer.toml [test_ratchet]. Returns problems.
// Tightening is always fine; loosening needs an owner allowance in pointer.toml.
export function loosened(base, cur, allow = {}) {
  const out = [];
  const slack = (k, test) => (allow.allow_loosen?.[k] || 0) + (test ? (allow.allow_removed || []).length : 0);
  for (const k of [...TEST_KEYS, ...DEBT_KEYS]) {
    const b = base.ratchet?.[k], c = cur.ratchet?.[k];
    if (b === undefined || c === undefined) continue;
    const test = TEST_KEYS.includes(k);
    const by = test ? b - c : c - b;
    if (by > slack(k, test)) out.push(`ratchet.toml:1: [ratchet].${k} loosened ${b} -> ${c} vs base; needs an allowance in pointer.toml [test_ratchet]`);
  }
  const was = new Map((base.analyzer?.baseline || []).map((e) => [`${e.file} ${e.rule}`, e.count]));
  let raised = 0;
  for (const e of cur.analyzer?.baseline || []) raised += Math.max(0, e.count - (was.get(`${e.file} ${e.rule}`) || 0));
  if (raised > (allow.allow_loosen?.analyzer_baseline_total || 0)) out.push(`ratchet.toml:1: [analyzer].baseline gained ${raised} allowed issue(s) vs base; needs an allowance in pointer.toml [test_ratchet]`);
  return out;
}

// ratchet.toml of <ref>; before the split it lived in pointer.toml. null when neither has it.
function baseRatchet(ref) {
  for (const f of ['ratchet.toml', 'pointer.toml']) {
    try { const d = toml(sh('git', ['show', `${ref}:${f}`])); if (d.ratchet) return d; } catch { /* try the next */ }
  }
  return null;
}

function main() {
  const now = counts();
  if (process.argv.includes('--print')) { for (const k of [...TEST_KEYS, ...DEBT_KEYS]) console.log(`${k} = ${now[k]}`); return; }
  const { problems, notes } = compare(now, config('ratchet'), config('test_ratchet.allow_removed'));
  if (notes.length) console.log(notes.join('\n'));
  if (problems.length) { console.log(problems.join('\n')); process.exit(1); }
  const a = process.argv, i = a.indexOf('--base');
  if (i > 0) {
    const base = baseRatchet(a[i + 1]);
    if (!base) console.log(`ratchet --base: no baseline in ${a[i + 1]}; skipped`);
    else {
      const bad = loosened(base, toml(read('ratchet.toml')), config('test_ratchet'));
      if (bad.length) { console.log(bad.join('\n')); process.exit(1); }
    }
  }
  console.log('ratchet: ok');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main();

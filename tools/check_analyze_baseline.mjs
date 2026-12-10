#!/usr/bin/env node
// Fails if `flutter analyze`'s output (piped in on stdin) is not a finished run, or has more issues of
// a rule in a file than ratchet.toml [analyzer].baseline allows (docs/topics/07_testing_and_tooling.md).
// Fewer is fine: that's a fix.
// Usage: flutter analyze --no-fatal-infos | node tools/check_analyze_baseline.mjs
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const input = readFileSync(0, 'utf8');

if (!/No issues found|issues? found/.test(input)) {
  console.error('flutter analyze did not finish (no "issues found" line); not trusting an empty log.');
  process.exit(1);
}

const allowed = new Map();
for (const b of JSON.parse(
  execFileSync('python3', [path.join(root, 'tools/state/config.py'), 'get', 'analyzer.baseline'], { cwd: root, encoding: 'utf8' }),
)) allowed.set(`${b.file} ${b.rule}`, b.count);

const issueLine = /^\s*(?:info|warning|error)\s+•\s+.+\s+•\s+(\S+)\s+•\s+(\S+)\s*$/;
const seen = new Map();
const lines = new Map();
for (const line of input.split('\n')) {
  const m = line.match(issueLine);
  if (!m) continue;
  const key = `${m[1].replace(/:\d+:\d+$/, '')} ${m[2]}`;
  seen.set(key, (seen.get(key) ?? 0) + 1);
  lines.set(key, [...(lines.get(key) ?? []), line.trim()]);
}

const over = [...seen].filter(([k, n]) => n > (allowed.get(k) ?? 0));
if (over.length > 0) {
  console.error('Analyzer issues beyond ratchet.toml [analyzer].baseline:');
  for (const [k] of over) for (const l of lines.get(k)) console.error('  ' + l);
  process.exit(1);
}
console.log('flutter analyze: no issues beyond the baseline.');

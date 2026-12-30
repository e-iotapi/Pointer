#!/usr/bin/env node
// Agent pickup queue: open sentinel-bug issues (or a local findings.json with --local), P0 first, each
// with its replay command.
// Usage: node tools/e2e/sentinel_queue.mjs [--local [build/qa/sentinel/findings.json]] [--repo owner/name] [--json]
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { FIXED_LABEL, LABEL, fingerprintOf, pickClient, redact, stateOf } from './sentinel_issues.mjs';

const RANK = { P0: 0, P1: 1, P2: 2 };

/// Sorts queue items ({ severity, ... }) P0 -> P1 -> P2, most occurrences first within a severity.
export const sortQueue = (items) => [...items].sort((a, b) => (RANK[a.severity] ?? 9) - (RANK[b.severity] ?? 9) || (b.occurrences ?? 1) - (a.occurrences ?? 1));

export function fromIssue(i) {
  const sev = i.labels.find((l) => /^p[012]$/.test(l))?.toUpperCase() ?? i.body.match(/\| Severity \| (P[012]) \|/)?.[1] ?? 'P2';
  return {
    severity: sev, code: i.body.match(/\| Oracle code \| `(\w+)` \|/)?.[1] ?? '?', title: i.title, number: i.number,
    fingerprint: fingerprintOf(i.body), occurrences: stateOf(i.body).occurrences, possiblyFixed: i.labels.includes(FIXED_LABEL),
    replayCommand: i.body.match(/```bash\n([^\n]+)\n```/)?.[1] ?? null,
  };
}

export function fromFindings(report) {
  return (report.findings ?? []).map((f) => ({
    severity: f.severity, code: f.code, title: redact(`${f.code} ${f.route}: ${f.message}`), number: null,
    fingerprint: f.fingerprint, occurrences: f.occurrences ?? 1, possiblyFixed: false, replayCommand: f.replayCommand,
  }));
}

export function renderQueue(items) {
  if (!items.length) return 'sentinel queue: empty\n';
  return items.map((q, n) => [
    `${n + 1}. ${q.severity} ${q.code}${q.number ? ` #${q.number}` : ''}${q.possiblyFixed ? ' (possibly fixed)' : ''} x${q.occurrences}`,
    `   ${q.title}`,
    `   replay: ${q.replayCommand ?? '(none)'}`,
  ].join('\n')).join('\n') + '\n';
}

async function main(args) {
  const i = args.indexOf('--local');
  let items;
  if (i >= 0) {
    const file = args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : 'build/qa/sentinel/findings.json';
    items = fromFindings(JSON.parse(readFileSync(file, 'utf8')));
  } else {
    const r = args.indexOf('--repo');
    const repo = r >= 0 ? args[r + 1] : process.env.GITHUB_REPOSITORY
      ?? spawnSync('gh', ['repo', 'view', '--json', 'nameWithOwner', '--jq', '.nameWithOwner'], { encoding: 'utf8' }).stdout.trim();
    const client = repo ? pickClient(repo) : null;
    if (!client) { console.error(`sentinel_queue: no GitHub access; use --local to read findings.json (label ${LABEL})`); return 1; }
    items = (await client.listOpen()).map(fromIssue);
  }
  const sorted = sortQueue(items);
  process.stdout.write(args.includes('--json') ? `${JSON.stringify(sorted, null, 2)}\n` : renderQueue(sorted));
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).then((c) => { process.exitCode = c; }, (e) => { console.error(`sentinel_queue: ${e.message}`); process.exitCode = 1; });
}

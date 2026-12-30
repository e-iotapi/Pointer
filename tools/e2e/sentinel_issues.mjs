#!/usr/bin/env node
// Syncs sentinel findings with GitHub Issues, one issue per fingerprint (`<!-- sentinel-fp:<hash> -->`):
//   new fingerprint            -> issue labelled sentinel-bug, staging, p0|p1|p2
//   open issue seen again      -> "Still reproducing on SHA <sha> (occurrence #N)" comment
//   open issue absent from 2 clean runs on a newer SHA -> `sentinel-possibly-fixed` label (removed if it comes back)
// Per-issue state rides in the body (`<!-- sentinel-state:{...} -->`), so no cache is needed.
// Usage: node tools/e2e/sentinel_issues.mjs --in build/qa/sentinel/findings.json [--repo owner/name] [--dry-run]
// Auth: GH_TOKEN / GITHUB_TOKEN (REST), else an authenticated `gh`; with neither it exits 0 and says so.
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

export const LABEL = 'sentinel-bug';
export const FIXED_LABEL = 'sentinel-possibly-fixed';
export const CLEAN_RUNS_TO_FIX = 2;
const FP_RE = /<!-- sentinel-fp:([0-9a-f]{16,64}) -->/;
const STATE_RE = /<!-- sentinel-state:(\{.*?\}) -->/;

/// Masks emails and bearer tokens before anything leaves the machine.
export const redact = (s) => String(s ?? '')
  .replace(/[\w.+-]+@[\w-]+(\.[\w-]+)+/g, '<email>')
  .replace(/(Bearer|token)\s+[\w.-]{12,}/gi, '$1 <redacted>')
  .replace(/([?&](key|token|access_token)=)[^&\s]+/gi, '$1<redacted>');

export const fingerprintOf = (body) => body?.match(FP_RE)?.[1] ?? null;
export function stateOf(body) {
  try { return { occurrences: 1, absent: 0, absentShas: [], lastSeenSha: null, ...JSON.parse(body?.match(STATE_RE)?.[1] ?? '{}') }; } catch { return { occurrences: 1, absent: 0, absentShas: [], lastSeenSha: null }; }
}
export function withState(body, state) {
  const tag = `<!-- sentinel-state:${JSON.stringify(state)} -->`;
  return STATE_RE.test(body) ? body.replace(STATE_RE, tag) : body.replace(FP_RE, (m) => `${m}\n${tag}`);
}

export function issueTitle(f) {
  return `[sentinel] ${f.severity} ${f.code} ${f.route}: ${redact(f.message).replace(/\s+/g, ' ').slice(0, 90)}`;
}

export function issueBody(f, run, runUrl = null) {
  const list = (items, fmt) => (items?.length ? items.map(fmt).join('\n') : '_none_');
  const id = f.fingerprint.slice(0, 16);
  const parts = [
    `<!-- sentinel-fp:${f.fingerprint} -->`,
    `<!-- sentinel-state:${JSON.stringify({ occurrences: 1, absent: 0, absentShas: [], lastSeenSha: run.sha })} -->`,
    `## ${f.severity} \`${f.code}\` on \`${f.route}\``,
    '',
    redact(f.message),
    '',
    '| | |', '|---|---|',
    `| Oracle code | \`${f.code}\` |`,
    `| Severity | ${f.severity} |`,
    `| Persona / viewport | ${f.persona ?? 'run-level'} / ${f.viewport ?? '-'} |`,
    `| Staging SHA | \`${run.sha}\` |`,
    `| Seed / mode | ${run.seed} / ${run.mode} |`,
    `| Signature | \`${redact(f.signature)}\` |`,
    '',
    '### Replay', '', '```bash', f.replayCommand, '```', '',
    '### Steps before it', '', list(f.steps, (s, i) => `${i + 1}. ${redact(s)}`), '',
    '### Console errors', '', list(f.consoleErrors, (e) => `- \`${redact(e.text ?? e.message).split('\n')[0].slice(0, 240)}\``), '',
    '### Failed requests', '', list(f.failedRequests, (r) => `- ${r.status} ${r.method ?? ''} \`${redact(r.url).slice(0, 200)}\``), '',
    '### Artifacts', '',
    `Screenshot \`shots/${id}.png\`${f.trace ? ` and trace \`traces/${id}.zip\`` : ''} are in the run's \`sentinel\` artifact${runUrl ? ` (${runUrl})` : ''}. Open a trace with \`npx playwright show-trace <zip>\`.`,
  ];
  if (f.code === 'PERF_REGRESSION') parts.push('', '### Performance context', '', '```json', JSON.stringify(f.evidence ?? {}, null, 2), '```');
  return parts.join('\n') + '\n';
}

/// Pure planner: what to do given this run's report and the open sentinel issues.
/// Returns [{ kind: 'create'|'comment'|'label'|'unlabel'|'state', ... }].
export function planSync(report, openIssues, { runUrl = null } = {}) {
  const run = report.run ?? {};
  const actions = [];
  const byFp = new Map();
  for (const i of openIssues) { const fp = fingerprintOf(i.body); if (fp) byFp.set(fp, i); }
  const seen = new Set();
  for (const f of report.findings ?? []) {
    seen.add(f.fingerprint);
    const issue = byFp.get(f.fingerprint);
    if (!issue) {
      actions.push({ kind: 'create', fingerprint: f.fingerprint, title: issueTitle(f), body: issueBody(f, run, runUrl), labels: [LABEL, 'staging', f.severity.toLowerCase()] });
      continue;
    }
    const st = stateOf(issue.body);
    const next = { ...st, occurrences: st.occurrences + 1, absent: 0, absentShas: [], lastSeenSha: run.sha };
    actions.push({ kind: 'comment', number: issue.number, body: `Still reproducing on SHA \`${run.sha}\` (occurrence #${next.occurrences}), seed ${run.seed}.\n\n\`\`\`bash\n${f.replayCommand}\n\`\`\`` });
    actions.push({ kind: 'state', number: issue.number, body: withState(issue.body, next) });
    if ((issue.labels ?? []).includes(FIXED_LABEL)) actions.push({ kind: 'unlabel', number: issue.number, label: FIXED_LABEL });
  }
  // Absence only counts after a run that finished and covered the issue's persona.
  if (run.crashed) return actions;
  for (const [fp, issue] of byFp) {
    if (seen.has(fp)) continue;
    const persona = issue.body.match(/\| Persona \/ viewport \| ([\w-]+) \//)?.[1];
    if (persona && persona !== 'run-level' && run.personas && !run.personas.includes(persona)) continue;
    const st = stateOf(issue.body);
    if (!run.sha || run.sha === st.lastSeenSha || st.absentShas.includes(run.sha)) continue; // only newer SHAs count
    const next = { ...st, absent: st.absent + 1, absentShas: [...st.absentShas, run.sha] };
    actions.push({ kind: 'state', number: issue.number, body: withState(issue.body, next) });
    if (next.absent >= CLEAN_RUNS_TO_FIX && !(issue.labels ?? []).includes(FIXED_LABEL)) actions.push({ kind: 'label', number: issue.number, label: FIXED_LABEL });
  }
  return actions;
}

/// Applies [actions] through [client] ({ createIssue, comment, updateBody, addLabel, removeLabel }).
export async function applySync(actions, client) {
  const done = [];
  for (const a of actions) {
    if (a.kind === 'create') done.push({ ...a, number: (await client.createIssue({ title: a.title, body: a.body, labels: a.labels })).number });
    else if (a.kind === 'comment') { await client.comment(a.number, a.body); done.push(a); }
    else if (a.kind === 'state') { await client.updateBody(a.number, a.body); done.push(a); }
    else if (a.kind === 'label') { await client.addLabel(a.number, a.label); done.push(a); }
    else if (a.kind === 'unlabel') { await client.removeLabel(a.number, a.label); done.push(a); }
  }
  return done;
}

// ---- GitHub clients -----------------------------------------------------------------------------

const norm = (i) => ({ number: i.number, title: i.title, body: i.body ?? '', labels: (i.labels ?? []).map((l) => (typeof l === 'string' ? l : l.name)) });

export function restClient(repo, token, api = process.env.GITHUB_API_URL ?? 'https://api.github.com') {
  const call = async (method, path, body) => {
    const res = await fetch(`${api}/repos/${repo}${path}`, {
      method, headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'User-Agent': 'pointer-sentinel' },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (!res.ok && res.status !== 404) throw new Error(`GitHub ${method} ${path}: ${res.status} ${await res.text()}`);
    return res.status === 204 ? null : res.json().catch(() => null);
  };
  return {
    async listOpen() {
      const out = [];
      for (let page = 1; page < 20; page++) {
        const batch = await call('GET', `/issues?state=open&labels=${LABEL}&per_page=100&page=${page}`);
        out.push(...(batch ?? []).filter((i) => !i.pull_request).map(norm));
        if (!batch || batch.length < 100) break;
      }
      return out;
    },
    createIssue: (i) => call('POST', '/issues', i),
    comment: (n, body) => call('POST', `/issues/${n}/comments`, { body }),
    updateBody: (n, body) => call('PATCH', `/issues/${n}`, { body }),
    addLabel: (n, label) => call('POST', `/issues/${n}/labels`, { labels: [label] }),
    removeLabel: (n, label) => call('DELETE', `/issues/${n}/labels/${encodeURIComponent(label)}`),
  };
}

export function ghClient(repo) {
  const gh = (args, input) => {
    const r = spawnSync('gh', ['api', ...args], { encoding: 'utf8', input, maxBuffer: 1 << 26 });
    if (r.status !== 0) throw new Error(`gh api ${args.join(' ')}: ${r.stderr.trim()}`);
    return r.stdout.trim() ? JSON.parse(r.stdout) : null;
  };
  const send = (method, path, body) => gh(['-X', method, `repos/${repo}${path}`, '--input', '-'], JSON.stringify(body));
  return {
    listOpen: async () => (gh(['--paginate', `repos/${repo}/issues?state=open&labels=${LABEL}&per_page=100`, '--jq', '[.[] | select(.pull_request == null)]']) ?? []).map(norm),
    createIssue: async (i) => send('POST', '/issues', i),
    comment: async (n, body) => send('POST', `/issues/${n}/comments`, { body }),
    updateBody: async (n, body) => send('PATCH', `/issues/${n}`, { body }),
    addLabel: async (n, label) => send('POST', `/issues/${n}/labels`, { labels: [label] }),
    removeLabel: async (n, label) => gh(['-X', 'DELETE', `repos/${repo}/issues/${n}/labels/${encodeURIComponent(label)}`]),
  };
}

/// REST with a token, else `gh` when it is signed in, else null.
export function pickClient(repo) {
  const token = process.env.GH_TOKEN ?? process.env.GITHUB_TOKEN;
  if (token) return restClient(repo, token);
  const ok = spawnSync('gh', ['auth', 'status'], { encoding: 'utf8' });
  return ok.status === 0 ? ghClient(repo) : null;
}

function repoName(arg) {
  if (arg) return arg;
  if (process.env.GITHUB_REPOSITORY) return process.env.GITHUB_REPOSITORY;
  const r = spawnSync('gh', ['repo', 'view', '--json', 'nameWithOwner', '--jq', '.nameWithOwner'], { encoding: 'utf8' });
  return r.status === 0 ? r.stdout.trim() : null;
}

async function main(args) {
  const val = (f) => { const i = args.indexOf(f); return i >= 0 ? args[i + 1] : undefined; };
  const file = val('--in') ?? 'build/qa/sentinel/findings.json';
  let report;
  try { report = JSON.parse(readFileSync(file, 'utf8')); } catch (e) { console.log(`sentinel_issues: no report at ${file} (${e.message}); nothing to sync`); return 0; }
  const dry = args.includes('--dry-run');
  const repo = repoName(val('--repo'));
  const client = repo ? pickClient(repo) : null;
  const runUrl = process.env.GITHUB_RUN_ID && process.env.GITHUB_REPOSITORY
    ? `${process.env.GITHUB_SERVER_URL ?? 'https://github.com'}/${process.env.GITHUB_REPOSITORY}/actions/runs/${process.env.GITHUB_RUN_ID}` : null;
  if (!client && !dry) { console.log('sentinel_issues: no GH_TOKEN and no signed-in gh; skipped'); return 0; }
  const open = client ? await client.listOpen() : [];
  const actions = planSync(report, open, { runUrl });
  for (const a of actions) console.log(`${dry ? '[dry-run] ' : ''}${a.kind}${a.number ? ` #${a.number}` : ''}${a.title ? ` ${a.title}` : ''}${a.label ? ` ${a.label}` : ''}`);
  if (!actions.length) console.log('sentinel_issues: nothing to do');
  if (!dry) await applySync(actions, client);
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).then((c) => { process.exitCode = c; }, (e) => { console.error(`sentinel_issues: ${e.message}`); process.exitCode = 1; });
}

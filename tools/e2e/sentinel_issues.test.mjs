// node --test tools/e2e/sentinel_issues.test.mjs (no network: a fake GitHub client)
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { FIXED_LABEL, LABEL, applySync, fingerprintOf, issueBody, planSync, redact, stateOf } from './sentinel_issues.mjs';

const FP_A = 'a'.repeat(64), FP_B = 'b'.repeat(64);
const finding = (fingerprint, over = {}) => ({
  fingerprint, code: 'BACKEND_OR_RULES_ERROR', severity: 'P1', route: '/admin/roster', signature: 'POST <n> /v1',
  message: 'POST https://firestore.googleapis.com/v1/x answered 503 for owner@example.test', persona: 'admin', viewport: 'desktop',
  replayCommand: 'node tools/e2e/sentinel.mjs --target staging --seed 7 --personas admin', steps: ['route /admin', 'click /admin [Roster]'],
  consoleErrors: [{ text: 'FirebaseError: [code=unavailable]' }], failedRequests: [{ status: 503, method: 'POST', url: 'https://firestore.googleapis.com/v1/x?key=AIzaSECRET' }],
  trace: 'build/qa/sentinel/traces/aaaa.zip', evidence: {}, ...over,
});
const report = (sha, findings, over = {}) => ({ run: { sha, seed: 7, mode: 'readonly', personas: ['student_full', 'admin', 'owner'], crashed: null, ...over }, findings });
const issueFor = (number, f, sha, extra = {}) => {
  let body = issueBody(f, { sha, seed: 7, mode: 'readonly' });
  if (extra.state) body = body.replace(/<!-- sentinel-state:\{.*?\} -->/, `<!-- sentinel-state:${JSON.stringify(extra.state)} -->`);
  return { number, title: 't', body, labels: [LABEL, 'staging', 'p1', ...(extra.labels ?? [])] };
};

function fakeClient() {
  const calls = [];
  let next = 100;
  return {
    calls,
    createIssue: async (i) => { calls.push(['create', i]); return { number: next++ }; },
    comment: async (n, b) => calls.push(['comment', n, b]),
    updateBody: async (n, b) => calls.push(['updateBody', n, b]),
    addLabel: async (n, l) => calls.push(['addLabel', n, l]),
    removeLabel: async (n, l) => calls.push(['removeLabel', n, l]),
  };
}

test('a new fingerprint creates one labelled issue with the dedupe marker, replay and redactions', async () => {
  const actions = planSync(report('sha1', [finding(FP_A)]), []);
  assert.deepEqual(actions.map((a) => a.kind), ['create']);
  const c = actions[0];
  assert.deepEqual(c.labels, [LABEL, 'staging', 'p1']);
  assert.equal(fingerprintOf(c.body), FP_A);
  assert.match(c.title, /^\[sentinel\] P1 BACKEND_OR_RULES_ERROR \/admin\/roster: /);
  assert.match(c.body, /node tools\/e2e\/sentinel\.mjs --target staging --seed 7 --personas admin/);
  assert.match(c.body, /\| Staging SHA \| `sha1` \|/);
  assert.match(c.body, /1\. route \/admin\n2\. click \/admin \[Roster\]/);
  assert.match(c.body, /traces\/aaaaaaaaaaaaaaaa\.zip/);
  assert.ok(!c.body.includes('owner@example.test') && !c.title.includes('owner@example.test'), 'emails are masked');
  assert.ok(!c.body.includes('AIzaSECRET'), 'API keys in URLs are masked');
  const client = fakeClient();
  const done = await applySync(actions, client);
  assert.equal(client.calls[0][0], 'create');
  assert.equal(done[0].number, 100);
});

test('an open issue seen again gets a "still reproducing" comment, its occurrence count goes up, no duplicate issue', async () => {
  const open = [issueFor(12, finding(FP_A), 'sha1')];
  const actions = planSync(report('sha2', [finding(FP_A)]), open);
  assert.deepEqual(actions.map((a) => a.kind), ['comment', 'state']);
  assert.match(actions[0].body, /^Still reproducing on SHA `sha2` \(occurrence #2\)/);
  assert.equal(stateOf(actions[1].body).occurrences, 2);
  assert.equal(stateOf(actions[1].body).lastSeenSha, 'sha2');
  const client = fakeClient();
  await applySync(actions, client);
  assert.deepEqual(client.calls.map((c) => [c[0], c[1]]), [['comment', 12], ['updateBody', 12]]);
});

test('absent for 2 clean runs on newer SHAs -> sentinel-possibly-fixed, and not before', () => {
  const issue = issueFor(12, finding(FP_A), 'sha1');
  const first = planSync(report('sha2', [finding(FP_B)]), [issue]);
  assert.deepEqual(first.filter((a) => a.number === 12).map((a) => a.kind), ['state'], 'one clean run only counts');
  const after1 = { ...issue, body: first.find((a) => a.number === 12).body };
  assert.equal(stateOf(after1.body).absent, 1);
  assert.deepEqual(planSync(report('sha2', []), [after1]), [], 'the same SHA again does not count twice');
  const second = planSync(report('sha3', []), [after1]);
  assert.deepEqual(second.map((a) => a.kind), ['state', 'label']);
  assert.equal(second[1].label, FIXED_LABEL);
});

test('absence does not count on the SHA it was last seen on, after a crashed run, or when its persona was not run', () => {
  const issue = issueFor(12, finding(FP_A), 'sha1');
  assert.deepEqual(planSync(report('sha1', []), [issue]), []);
  assert.deepEqual(planSync(report('sha2', [], { crashed: 'browser died' }), [issue]), []);
  assert.deepEqual(planSync(report('sha2', [], { personas: ['student_full'] }), [issue]), []);
});

test('a possibly-fixed issue that reproduces again loses the label and resets its absence', () => {
  const issue = issueFor(12, finding(FP_A), 'sha1', { labels: [FIXED_LABEL], state: { occurrences: 3, absent: 2, absentShas: ['sha2', 'sha3'], lastSeenSha: 'sha1' } });
  const actions = planSync(report('sha4', [finding(FP_A)]), [issue]);
  assert.deepEqual(actions.map((a) => a.kind), ['comment', 'state', 'unlabel']);
  assert.match(actions[0].body, /occurrence #4/);
  assert.deepEqual(stateOf(actions[1].body), { occurrences: 4, absent: 0, absentShas: [], lastSeenSha: 'sha4' });
});

test('issues without a sentinel marker are ignored; redact masks emails and tokens', () => {
  const foreign = { number: 5, body: 'a human-written bug', labels: [LABEL] };
  assert.deepEqual(planSync(report('sha2', []), [foreign]), []);
  assert.equal(redact('a@b.example.test Bearer abcdefghijklmnop ?key=XYZ'), '<email> Bearer <redacted> ?key=<redacted>');
});

test('PERF_REGRESSION issues carry the perf evidence', () => {
  const f = finding(FP_B, { code: 'PERF_REGRESSION', severity: 'P2', route: '/', persona: null, evidence: { metric: 'nav p95', current: 4000, median: 1000, runs: 6 } });
  const [c] = planSync(report('sha1', [f]), []);
  assert.deepEqual(c.labels, [LABEL, 'staging', 'p2']);
  assert.match(c.body, /### Performance context[\s\S]*"median": 1000/);
});

test('the pickup queue sorts P0 -> P1 -> P2 and reads severity, code and replay back from issues', async () => {
  const { fromIssue, fromFindings, renderQueue, sortQueue } = await import('./sentinel_queue.mjs');
  const p2 = issueFor(3, finding(FP_A, { severity: 'P2', code: 'MOBILE_LAYOUT_CLIP' }), 'sha1');
  p2.labels = [LABEL, 'staging', 'p2'];
  const p0 = issueFor(4, finding(FP_B, { severity: 'P0', code: 'AUTH_GUARD_LEAK' }), 'sha1');
  p0.labels = [LABEL, 'staging', 'p0'];
  const q = sortQueue([fromIssue(p2), fromIssue(p0), ...fromFindings(report('sha1', [finding('c'.repeat(64))]))]);
  assert.deepEqual(q.map((x) => [x.severity, x.code]), [['P0', 'AUTH_GUARD_LEAK'], ['P1', 'BACKEND_OR_RULES_ERROR'], ['P2', 'MOBILE_LAYOUT_CLIP']]);
  assert.equal(q[0].replayCommand, 'node tools/e2e/sentinel.mjs --target staging --seed 7 --personas admin');
  assert.match(renderQueue(q), /^1\. P0 AUTH_GUARD_LEAK #4 x1/);
});

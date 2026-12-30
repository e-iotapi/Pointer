// node --test tools/e2e/sentinel_oracle.test.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  LIMITS, RULES, SEVERITY, computeFingerprint, computeRollingMedian, evaluatePerf, evaluateStep, filterNoise,
  normalizeRoute, normalizeSignature, renderPerfMarkdown, summarizePerf,
} from './sentinel_oracle.mjs';

const APP = 'https://pointer-staging.web.app';
const ctx = (over = {}) => ({ signedIn: true, validRoute: true, appOrigin: APP, workerOrigins: ['https://pointer-heads-staging.example.workers.dev'], redirects: [{ from: '/admin/terms', to: '/admin/roles' }, { from: '/reviews', to: '/more/reviews' }], ...over });
const clean = (over = {}) => ({ step: 'route', persona: 'student_full', path: '/calendar', booted: true, text: 'Calendar  Today  EEE F311 Lecture', stuckMs: 0, consoleErrors: [], pageErrors: [], requests: [{ url: `${APP}/main.dart.js`, status: 200 }], viewport: { width: 1280, height: 800 }, ...over });
const codes = (fs) => fs.map((f) => f.code);

test('every rule has a severity, P0 for crashes, blank pages and guard leaks', () => {
  assert.equal(RULES.length, 11); // 10 rules; rule 5 has two codes
  assert.deepEqual(['CRASH_EXCEPTION', 'BLANK_OR_STUCK', 'AUTH_GUARD_LEAK'].map((c) => SEVERITY[c]), ['P0', 'P0', 'P0']);
  assert.equal(SEVERITY.BROKEN_NAV_OR_RELOAD, 'P1');
  assert.equal(SEVERITY.PERF_REGRESSION, 'P2');
});

test('a clean route, reload, click, input and mobile step raise nothing', () => {
  assert.deepEqual(evaluateStep(clean(), ctx({ expectedPath: '/calendar' })), []);
  assert.deepEqual(evaluateStep(clean({ step: 'reload', reloadMs: 1800 }), ctx({ expectedPath: '/calendar', warm: true })), []);
  assert.deepEqual(evaluateStep(clean({ step: 'click', action: { label: 'Stats', role: 'button', enabled: true, active: false, responseMs: 120,
    before: { url: '/home', text: 'Home', semantics: 40, requests: 3 }, after: { url: '/stats', text: 'Stats', semantics: 52, requests: 5 } } }), ctx()), []);
  assert.deepEqual(evaluateStep(clean({ step: 'input', input: { label: 'Search', typed: 'EEE F311', value: 'EEE F311' } }), ctx()), []);
  assert.deepEqual(evaluateStep(clean({ viewport: { width: 390, height: 844 }, layout: [{ label: 'More', role: 'button', x: 300, y: 790, width: 80, height: 44 }, { label: 'Chip row', x: -200, y: 100, width: 900, height: 30, scrollable: true }] }), ctx()), []);
  assert.deepEqual(evaluateStep(clean({ path: '/home', step: 'deny' }), ctx({ denied: true, expectedPath: '/admin/people' })), []);
});

test('1. CRASH_EXCEPTION: a page error or a Flutter exception in console.error', () => {
  const a = evaluateStep(clean({ pageErrors: [{ message: "TypeError: Cannot read properties of null (reading 'uid')\n    at main.dart.js:1:2" }] }), ctx());
  assert.deepEqual(codes(a), ['CRASH_EXCEPTION']);
  assert.equal(a[0].severity, 'P0');
  for (const text of ['A RenderFlex overflowed by 42 pixels on the right.', 'Null check operator used on a null value', 'LateInitializationError: Field _store has not been initialized.', 'Bad state: No element', 'FirebaseException: [cloud_firestore/unavailable]'])
    assert.ok(codes(evaluateStep(clean({ consoleErrors: [{ text }] }), ctx())).includes('CRASH_EXCEPTION'), text);
});

test('2. BLANK_OR_STUCK: never booted, blank, a spinner over 15 s, or a dropped session', () => {
  assert.equal(evaluateStep(clean({ booted: false, text: '' }), ctx())[0].code, 'BLANK_OR_STUCK');
  assert.equal(evaluateStep(clean({ text: '   ' }), ctx())[0].signature, 'blank');
  assert.equal(evaluateStep(clean({ stuckMs: 16_000 }), ctx())[0].signature, 'spinner');
  assert.deepEqual(evaluateStep(clean({ stuckMs: 14_000 }), ctx()), []);
  assert.equal(evaluateStep(clean({ text: 'Pointer  Continue with Google' }), ctx())[0].signature, 'session-dropped');
  assert.deepEqual(evaluateStep(clean({ text: 'Continue with Google' }), ctx({ signedIn: false })), []);
});

test('3. BACKEND_OR_RULES_ERROR: first-party 5xx, Worker 4xx, Firestore refusals; not for denied probes', () => {
  const r = evaluateStep(clean({ requests: [{ url: 'https://firestore.googleapis.com/v1/projects/p/databases/(default)/documents:commit', status: 503, method: 'POST' }] }), ctx());
  assert.deepEqual(codes(r), ['BACKEND_OR_RULES_ERROR']);
  assert.equal(r[0].severity, 'P1');
  assert.deepEqual(codes(evaluateStep(clean({ requests: [{ url: 'https://pointer-heads-staging.example.workers.dev/heads/goa', status: 404 }] }), ctx())), ['BACKEND_OR_RULES_ERROR']);
  assert.deepEqual(codes(evaluateStep(clean({ consoleErrors: [{ text: '[code=permission-denied]: Missing or insufficient permissions. PERMISSION_DENIED' }] }), ctx())), ['BACKEND_OR_RULES_ERROR']);
  assert.deepEqual(evaluateStep(clean({ requests: [{ url: 'https://example.org/x', status: 500 }] }), ctx()), [], 'third-party 5xx is not ours');
  assert.deepEqual(evaluateStep(clean({ requests: [{ url: `${APP}/x`, status: 404 }] }), ctx()), [], 'a 404 on the app origin is not a backend error');
  assert.ok(!codes(evaluateStep(clean({ path: '/home', consoleErrors: [{ text: 'PERMISSION_DENIED' }] }), ctx({ denied: true, expectedPath: '/admin/people' }))).includes('BACKEND_OR_RULES_ERROR'));
});

test('4. USER_ERROR_BANNER: visible problem text or the not-found page on a valid route', () => {
  for (const s of ['That did not work', 'Not allowed', 'No connection', 'Something went wrong', "This page doesn't exist"])
    assert.deepEqual(codes(evaluateStep(clean({ text: `Calendar ${s}` }), ctx())), ['USER_ERROR_BANNER'], s);
  assert.deepEqual(evaluateStep(clean({ text: 'Not allowed' }), ctx({ validRoute: false })), []);
});

test('5. BROKEN_NAV_OR_RELOAD and AUTH_GUARD_LEAK', () => {
  const bounced = evaluateStep(clean({ step: 'reload', path: '/home' }), ctx({ expectedPath: '/admin/roster' }));
  assert.deepEqual(codes(bounced), ['BROKEN_NAV_OR_RELOAD']);
  assert.equal(bounced[0].severity, 'P1');
  assert.deepEqual(codes(evaluateStep(clean({ step: 'reload', booted: false, text: '' }), ctx({ expectedPath: '/calendar' }))), ['BLANK_OR_STUCK', 'BROKEN_NAV_OR_RELOAD']);
  assert.deepEqual(codes(evaluateStep(clean({ step: 'reload', path: '/calendar', text: "Calendar This page doesn't exist" }), ctx({ expectedPath: '/calendar' }))), ['USER_ERROR_BANNER', 'BROKEN_NAV_OR_RELOAD']);
  // Intentional redirects (contracts/flows.toml) are not broken navigation.
  assert.deepEqual(evaluateStep(clean({ path: '/admin/roles' }), ctx({ expectedPath: '/admin/terms' })), []);
  assert.deepEqual(evaluateStep(clean({ path: '/more/reviews/EEE F311' }), ctx({ expectedPath: '/reviews/EEE F311' })), []);
  const leak = evaluateStep(clean({ step: 'deny', path: '/admin/people', persona: 'student_full', text: 'People  Owners  Admins' }), ctx({ denied: true, expectedPath: '/admin/people' }));
  assert.deepEqual(codes(leak), ['AUTH_GUARD_LEAK']);
  assert.equal(leak[0].severity, 'P0');
  assert.deepEqual(codes(evaluateStep(clean({ step: 'deny', path: '/maintain/goa/ELEC', persona: 'cr' }), ctx({ denied: true, expectedPath: '/maintain/goa/ELEC/succession' }))), ['AUTH_GUARD_LEAK']);
});

test('6. STATE_NOT_PERSISTED: a mutation that reverts after a reload', () => {
  const f = evaluateStep(clean({ step: 'mutation', path: '/settings', persist: { what: 'theme', expected: 'Dark', actual: 'Light' } }), ctx());
  assert.deepEqual(codes(f), ['STATE_NOT_PERSISTED']);
  assert.match(f[0].message, /"Dark" before the reload, "Light" after/);
  assert.deepEqual(evaluateStep(clean({ persist: { what: 'theme', expected: 'Dark', actual: 'Dark' } }), ctx()), []);
});

test('7. INPUT_DROPPED_OR_BROKEN: dropped, cleared or mangled characters', () => {
  assert.equal(evaluateStep(clean({ input: { label: 'Search', typed: 'EEE F311', value: 'EE F31' } }), ctx())[0].signature, 'Search dropped');
  assert.equal(evaluateStep(clean({ input: { label: 'Search', typed: 'EEE F311', value: '' } }), ctx())[0].signature, 'Search cleared');
  assert.equal(evaluateStep(clean({ input: { label: 'Search', typed: 'abc', value: 'acbx' } }), ctx())[0].code, 'INPUT_DROPPED_OR_BROKEN');
});

test('8. FROZEN_OR_DEAD_UI: an enabled, inactive control that changes nothing, or a slow response', () => {
  const same = { url: '/more', text: 'More Settings', semantics: 30, requests: 4 };
  const dead = evaluateStep(clean({ step: 'click', action: { label: 'Settings', role: 'button', enabled: true, active: false, before: same, after: { ...same } } }), ctx());
  assert.deepEqual(codes(dead), ['FROZEN_OR_DEAD_UI']);
  assert.equal(dead[0].severity, 'P2');
  assert.deepEqual(evaluateStep(clean({ action: { label: 'Home', enabled: true, active: true, before: same, after: same } }), ctx()), [], 'the active tab may do nothing');
  assert.deepEqual(evaluateStep(clean({ action: { label: 'Save', enabled: false, before: same, after: same } }), ctx()), [], 'a disabled button may do nothing');
  assert.equal(evaluateStep(clean({ action: { label: 'Stats', enabled: true, responseMs: 2600, before: same, after: { ...same, url: '/stats' } } }), ctx())[0].signature, 'stall Stats');
});

test('9. MOBILE_LAYOUT_CLIP: zero-sized or overflowing controls at 390 px only', () => {
  const vp = { width: 390, height: 844 };
  assert.deepEqual(codes(evaluateStep(clean({ viewport: vp, layout: [{ label: 'Save', role: 'button', x: 330, y: 700, width: 100, height: 40 }] }), ctx())), ['MOBILE_LAYOUT_CLIP']);
  assert.match(evaluateStep(clean({ viewport: vp, layout: [{ label: 'Next', x: 10, y: 10, width: 0, height: 20 }] }), ctx())[0].message, /zero-sized/);
  assert.deepEqual(evaluateStep(clean({ viewport: vp, layout: [{ label: 'Edge', x: 300, y: 0, width: 93, height: 40 }] }), ctx()), [], 'within the 4 px slack');
  assert.deepEqual(evaluateStep(clean({ layout: [{ label: 'Save', x: 1250, y: 0, width: 100, height: 40 }] }), ctx()), [], 'desktop is not checked');
});

test('10. PERF_REGRESSION per step: warm nav over 5 s, cold boot over 30 s, a long task over 2.5 s', () => {
  assert.equal(evaluateStep(clean({ navMs: 5200 }), ctx({ warm: true }))[0].signature, 'warm-nav');
  assert.deepEqual(evaluateStep(clean({ navMs: 5200 }), ctx({ warm: false })), [], 'a cold first load is judged by the boot limit');
  assert.equal(evaluateStep(clean({ bootMs: 31_000 }), ctx())[0].signature, 'cold-boot');
  assert.equal(evaluateStep(clean({ step: 'click', longTasks: [120, 2700] }), ctx())[0].signature, 'long-task');
  assert.deepEqual(evaluateStep(clean({ navMs: 4900, bootMs: 29_000, longTasks: [2400] }), ctx({ warm: true })), []);
});

test('noise: analytics, fonts, aborted requests and Firestore channel teardown are dropped', () => {
  const kept = filterNoise([
    { url: 'https://www.googletagmanager.com/gtag/js?id=G-1', status: 0 },
    { text: 'Failed to load https://www.google-analytics.com/g/collect' },
    { url: 'https://fonts.gstatic.com/s/x.woff2', status: 404 },
    { url: 'https://firestore.googleapis.com/google.firestore.v1.Firestore/Listen/channel?VER=8&TYPE=terminate', status: 400 },
    { url: `${APP}/favicon.ico`, status: 404 },
    { url: `${APP}/x`, failure: 'net::ERR_ABORTED' },
    { text: 'real error' },
  ]);
  assert.deepEqual(kept, [{ text: 'real error' }]);
  assert.deepEqual(evaluateStep(clean({ consoleErrors: [{ text: 'TypeError at https://www.googletagmanager.com/gtm.js' }], requests: [{ url: 'https://www.google-analytics.com/g/collect', status: 503 }] }), ctx()), []);
});

test('fingerprints ignore volatile ids, numbers, timestamps and queries, and separate real differences', () => {
  const a = computeFingerprint({ code: 'CRASH_EXCEPTION', route: '/more/contribute/edit/AbCdEfGhIjKlMnOpQrSt?as=contributor', signature: 'RangeError (index): Invalid value: 7 at 2026-12-30T10:00:00Z' });
  const b = computeFingerprint({ code: 'CRASH_EXCEPTION', route: '/more/contribute/edit/ZyXwVuTsRqPoNmLkJiHg?as=x', signature: 'RangeError (index): Invalid value: 12 at 2026-12-31T11:22:33Z' });
  assert.equal(a, b);
  assert.match(a, /^[0-9a-f]{64}$/);
  assert.notEqual(a, computeFingerprint({ code: 'CRASH_EXCEPTION', route: '/calendar', signature: 'RangeError (index): Invalid value: 7' }));
  assert.notEqual(a, computeFingerprint({ code: 'BLANK_OR_STUCK', route: '/more/contribute/edit/AbCdEfGhIjKlMnOpQrSt', signature: 'RangeError (index): Invalid value: 7' }));
  assert.equal(normalizeRoute('/course/EEE%20F311?as=student_full'), '/course/EEE F311');
  assert.equal(normalizeSignature('uid f20250001@goa.example.test at 12:30'), 'uid <email> at <n>:<n>');
  const f1 = evaluateStep(clean({ pageErrors: [{ message: 'Bad state: No element 41' }] }), ctx())[0];
  const f2 = evaluateStep(clean({ pageErrors: [{ message: 'Bad state: No element 97' }] }), ctx())[0];
  assert.equal(f1.fingerprint, f2.fingerprint);
});

const run = (navP95, reloadP95 = 900, actionP95 = 200) => summarizePerf({ bootMs: 6000, nav: [{ route: '/a', ms: navP95 }], reload: [{ route: '/a', ms: reloadP95 }], action: [actionP95] });

test('summarizePerf: p50/p95/max, the 5 slowest routes, long tasks and network', () => {
  const s = summarizePerf({ bootMs: 7000, nav: [100, 200, 300, 400, 500, 600, 700, 800, 900, 1000].map((ms, i) => ({ route: `/r${i}`, ms })),
    reload: [{ route: '/r1', ms: 1500 }], action: [50, 80, 400], longTasks: [60, 120], transferBytes: 5_242_880, requestCount: 87, heapBytes: 52_428_800 });
  assert.deepEqual([s.nav.p50, s.nav.p95, s.nav.max, s.nav.count], [500, 1000, 1000, 10]);
  assert.deepEqual(s.nav.slowest.map((x) => x.route), ['/r9', '/r8', '/r7', '/r6', '/r5']);
  assert.deepEqual(s.longTasks, { count: 2, maxMs: 120 });
  assert.deepEqual(s.network, { bytes: 5_242_880, requests: 87 });
  const md = renderPerfMarkdown(s, []);
  assert.match(md, /\| route nav p95 \| 1000 ms \| - \| - \|/);
  assert.match(md, /87 requests, 5\.00 MB/);
  assert.match(md, /Slowest routes: `\/r9` 1000 ms/);
});

test('PERF_REGRESSION rolling median: silent under 5 runs, fires over 2x with 5+ runs and p95 > 2 s', () => {
  const history4 = [1000, 1100, 900, 1000].map((x) => run(x));
  assert.deepEqual(evaluatePerf(run(4000), history4), [], 'fewer than 5 prior runs stays silent');
  const history5 = [...history4, run(1050)];
  assert.equal(computeRollingMedian(history5).navP95, 1000);
  const fired = evaluatePerf(run(4000), history5);
  assert.deepEqual(fired.map((f) => f.signature), ['nav p<n> vs median']);
  assert.equal(fired[0].evidence.median, 1000);
  assert.deepEqual(evaluatePerf(run(1900), [600, 600, 700, 650, 600].map((x) => run(x))), [], 'over 2x but under the 2 s floor');
  assert.deepEqual(evaluatePerf(run(2500), [1500, 1400, 1600, 1500, 1550].map((x) => run(x))), [], 'over 2 s but under 2x');
  assert.match(renderPerfMarkdown(run(4000), history5), /\| route nav p95 \| 4000 ms \| 1000 ms \| \+300% \|/);
});

test('PERF_REGRESSION absolute limits at run level', () => {
  const s = summarizePerf({ bootMs: LIMITS.coldBootMs + 1, nav: [{ route: '/admin/roster', ms: 6200 }], longTasks: [2600] });
  assert.deepEqual(evaluatePerf(s, []).map((f) => f.signature).sort(), ['cold-boot', 'long-task', 'warm-nav']);
  assert.equal(evaluatePerf(s, []).find((f) => f.signature === 'warm-nav').route, '/admin/roster');
});

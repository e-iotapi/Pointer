// Browser diagnostics for the T6 specs, the crawler and the sentinel: console errors, uncaught page
// errors and failed first-party requests, minus known third-party noise.
//   const diag = attachDiagnostics(page);  ...  expectClean(diag);
// or use the fixture: import { test } from './diagnostics.mjs' gives every test a `diag` that is
// attached to its page and dumped as JSON attachments when the test fails.
import { expect, test as base } from '@playwright/test';

/// Hosts whose failures and console noise are not ours (analytics, ads, Google Fonts).
export const NOISE_HOSTS = ['googletagmanager.com', 'google-analytics.com', 'doubleclick.net', 'fonts.googleapis.com', 'fonts.gstatic.com'];
const NOISE_RE = new RegExp(NOISE_HOSTS.map((h) => h.replace(/\./g, '\\.')).join('|'), 'i');

export const isNoise = (text = '') => NOISE_RE.test(String(text));

/// First party: the app's own origin, Firebase/Google APIs it calls and the Pointer Worker.
export function isFirstParty(url, appOrigin) {
  let u;
  try { u = new URL(url); } catch { return false; }
  if (isNoise(u.host)) return false;
  if (appOrigin && u.origin === appOrigin) return true;
  return /(^|\.)(googleapis\.com|firebaseapp\.com|web\.app|workers\.dev)$/.test(u.hostname)
    || /^(127\.0\.0\.1|localhost)$/.test(u.hostname);
}

/// Starts recording on [page]. Returns { consoleErrors, pageErrors, failedRequests, reset(), snapshot() }.
export function attachDiagnostics(page) {
  const d = { consoleErrors: [], pageErrors: [], failedRequests: [] };
  const origin = () => { try { return new URL(page.url()).origin; } catch { return null; } };
  page.on('console', (m) => {
    if (m.type() !== 'error') return;
    const text = m.text();
    const url = m.location()?.url ?? '';
    if (isNoise(text) || isNoise(url)) return;
    d.consoleErrors.push({ text: text.slice(0, 2000), url, at: page.url() });
  });
  page.on('pageerror', (e) => d.pageErrors.push({ message: String(e.message ?? e).slice(0, 2000), stack: String(e.stack ?? '').slice(0, 4000), at: page.url() }));
  page.on('response', (r) => {
    const status = r.status();
    if (status < 400 || !isFirstParty(r.url(), origin())) return;
    if (/\/Listen\/channel\?.*TYPE=terminate/.test(r.url())) return; // Firestore closing its own channel on unload
    d.failedRequests.push({ url: r.url().slice(0, 500), status, method: r.request().method(), at: page.url() });
  });
  page.on('requestfailed', (r) => {
    if (!isFirstParty(r.url(), origin())) return;
    const failure = r.failure()?.errorText ?? 'failed';
    if (/ERR_ABORTED/.test(failure)) return; // navigations and long-poll channels cancelled on purpose
    d.failedRequests.push({ url: r.url().slice(0, 500), status: 0, method: r.request().method(), failure, at: page.url() });
  });
  d.reset = () => { d.consoleErrors.length = 0; d.pageErrors.length = 0; d.failedRequests.length = 0; };
  d.snapshot = () => ({ consoleErrors: [...d.consoleErrors], pageErrors: [...d.pageErrors], failedRequests: [...d.failedRequests] });
  return d;
}

/// Fails if [diag] recorded anything. [allow]: RegExps for messages a caller expects (e.g. a denied write it provokes).
export function expectClean(diag, { allow = [], where = '' } = {}) {
  const ok = (s) => allow.some((re) => re.test(s));
  const ce = diag.consoleErrors.filter((e) => !ok(e.text));
  const pe = diag.pageErrors.filter((e) => !ok(e.message));
  const fr = diag.failedRequests.filter((e) => !ok(`${e.status} ${e.url}`));
  expect(pe, `${where} uncaught page errors`).toEqual([]);
  expect(ce, `${where} console errors`).toEqual([]);
  expect(fr, `${where} failed first-party requests`).toEqual([]);
}

/// The three JSON attachments the classifier (tools/e2e/classify.mjs) reads.
export async function attachReport(testInfo, diag) {
  const s = diag.snapshot();
  await testInfo.attach('console-errors', { body: JSON.stringify(s.consoleErrors, null, 2), contentType: 'application/json' });
  await testInfo.attach('page-errors', { body: JSON.stringify(s.pageErrors, null, 2), contentType: 'application/json' });
  await testInfo.attach('failed-network', { body: JSON.stringify(s.failedRequests, null, 2), contentType: 'application/json' });
}

/// Playwright test with an auto `diag` fixture: attached before the test, reported on failure.
export const test = base.extend({
  diag: [async ({ page }, use, testInfo) => {
    const diag = attachDiagnostics(page);
    page.pointerDiag = diag;
    await use(diag);
    if (testInfo.status !== testInfo.expectedStatus) await attachReport(testInfo, diag);
  }, { auto: true }],
});
export { expect };

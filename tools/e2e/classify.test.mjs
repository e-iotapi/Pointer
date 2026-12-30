// node --test tools/e2e/classify.test.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { classifyFailure, classifyReport, collectFailures, renderMarkdown } from './classify.mjs';

const att = (name, value) => ({ name, contentType: 'application/json', body: Buffer.from(JSON.stringify(value)).toString('base64') });
const spec = (title, status, error, attachments = []) => ({
  title, file: 'specs/x.spec.mjs',
  tests: [{ projectName: 'chromium', status, results: [{ status: status === 'expected' ? 'passed' : 'failed', error, attachments }] }],
});
const report = (...specs) => ({ suites: [{ title: 'x.spec.mjs', file: 'specs/x.spec.mjs', specs, suites: [] }] });

test('a clean run has no failures and says so', () => {
  const r = report(spec('ok', 'expected', undefined), spec('skipped', 'skipped', undefined));
  assert.deepEqual(classifyReport(r), []);
  assert.match(renderMarkdown([]), /no failures/);
});

test('an uncaught page error is an ACTUAL_APP_BUG, read from the attachment', () => {
  const r = report(spec('student home', 'unexpected', { message: 'Error: expect(received).toEqual(expected)\n uncaught page errors' },
    [att('page-errors', [{ message: "TypeError: Cannot read properties of null (reading 'id')" }]), att('console-errors', []), att('failed-network', [])]));
  const [row] = classifyReport(r);
  assert.equal(row.category, 'ACTUAL_APP_BUG');
  assert.match(row.reason, /uncaught page error: TypeError/);
  assert.equal(row.title, 'x.spec.mjs › student home');
});

test('a first-party 5xx or a visible error string is an ACTUAL_APP_BUG', () => {
  assert.equal(classifyFailure({ status: 'unexpected', message: 'expect failed', stack: '',
    diag: { consoleErrors: [], pageErrors: [], failedRequests: [{ url: 'https://firestore.googleapis.com/v1/x', status: 503 }] } }).category, 'ACTUAL_APP_BUG');
  const t = classifyFailure({ status: 'unexpected', message: 'found error text "That did not work"\nexpect(received).not.toContain(expected)', stack: '', diag: {} });
  assert.equal(t.category, 'ACTUAL_APP_BUG');
  assert.match(t.reason, /found error text/);
  assert.equal(classifyFailure({ status: 'unexpected', message: '"/admin/people" ended on http://x/home (a redirect away?)', stack: '', diag: {} }).category, 'ACTUAL_APP_BUG');
});

test('a missing control with a clean console is UI_DRIFT', () => {
  const t = classifyFailure({ status: 'unexpected', stack: '', diag: { consoleErrors: [], pageErrors: [], failedRequests: [] },
    message: "Error: Timed out 10000ms waiting for expect(locator).toBeVisible()\nLocator: getByRole('button', { name: 'Volunteer', exact: true })\nwaiting for getByRole('button', { name: 'Volunteer' })" });
  assert.equal(t.category, 'UI_DRIFT');
  assert.match(t.reason, /getByRole/);
});

test('connection refused, a closed browser or a retry pass is INFRA_FLAKE', () => {
  assert.equal(classifyFailure({ status: 'unexpected', message: 'page.goto: net::ERR_CONNECTION_REFUSED at http://127.0.0.1:5050/', stack: '', diag: {} }).category, 'INFRA_FLAKE');
  assert.equal(classifyFailure({ status: 'unexpected', message: 'Target page, context or browser has been closed', stack: '', diag: {} }).category, 'INFRA_FLAKE');
  assert.equal(classifyFailure({ status: 'flaky', message: '', stack: '', diag: {} }).category, 'INFRA_FLAKE');
  assert.equal(classifyFailure({ status: 'unexpected', message: 'expect failed', stack: '',
    diag: { pageErrors: [], consoleErrors: [], failedRequests: [{ url: 'http://127.0.0.1:8085/x', status: 0, failure: 'net::ERR_FAILED' }] } }).category, 'INFRA_FLAKE');
});

test('an error in the spec code itself is a TEST_DEFECT', () => {
  const t = classifyFailure({ status: 'unexpected', message: 'ReferenceError: visitAndChek is not defined', stack: 'at tools/e2e/specs/x.spec.mjs:12:5', diag: {} });
  assert.equal(t.category, 'TEST_DEFECT');
  assert.equal(classifyFailure({ status: 'unexpected', message: 'Error: /course/:id: :id is not mapped in tools/e2e/route_params.json', stack: '', diag: {} }).category, 'TEST_DEFECT');
  assert.equal(classifyFailure({ status: 'unexpected', message: 'strict mode violation: getByText(\'More\') resolved to 2 elements', stack: '', diag: {} }).category, 'TEST_DEFECT');
});

test('nested suites keep their titles and the markdown lists every category count', () => {
  const r = { suites: [{ title: 'a.spec.mjs', specs: [], suites: [{ title: 'student', specs: [spec('t1', 'unexpected', { message: 'net::ERR_CONNECTION_REFUSED' })] }] }] };
  const rows = classifyReport(r);
  assert.equal(collectFailures(r)[0].title, 'a.spec.mjs › student › t1');
  const md = renderMarkdown(rows);
  assert.match(md, /1 failure\(s\): ACTUAL_APP_BUG 0 · UI_DRIFT 0 · INFRA_FLAKE 1 · TEST_DEFECT 0/);
  assert.match(md, /\| INFRA_FLAKE \| specs\/x\.spec\.mjs: a\.spec\.mjs › student › t1 \|/);
});

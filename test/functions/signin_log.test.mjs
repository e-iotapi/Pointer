// functions/api/signin-log.js, the sign-in failure log. Kept out of functions/, which deploys whole.
import { after, before, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const src = readFileSync(new URL('../../functions/api/signin-log.js', import.meta.url), 'utf8');
const PROD = 'https://pointer-bits-pilani.pages.dev';
// What signInEntry() in lib/core/diag/sign_in_log.dart builds.
const ENTRY = {
  outcome: 'failed', stage: 'popup', code: 'popup-closed-by-user', message: 'The popup has been closed', attempt: 1, ms: 5400,
  ua: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)', device: 'ios', browser: 'safari', standalone: false, path: '/calculator/',
};

let onRequest, logs, n = 0;
const realLog = console.log;
before(() => { console.log = (l) => logs.push(l); });
after(() => { console.log = realLog; });
beforeEach(async () => {
  logs = [];
  // A fresh copy of the module per test: the counts live in it.
  ({ onRequest } = await import(`data:text/javascript;base64,${Buffer.from(`${src}\n//${n++}`).toString('base64')}`));
});

const send = (body, { method = 'POST', origin = PROD, ip = '10.0.0.1', headers = {} } = {}) => {
  const h = new Headers({ 'CF-Connecting-IP': ip, 'Content-Type': 'text/plain;charset=UTF-8', ...headers });
  if (origin) h.set('Origin', origin);
  const request = new Request(`${PROD}/api/signin-log`, {
    method, headers: h, body: method === 'GET' ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  });
  return onRequest({ request }).then((r) => r.status);
};

test('the app\'s beacon, a string sent as text/plain, is logged once', async () => {
  assert.equal(await send(ENTRY), 204);
  assert.deepEqual(JSON.parse(logs[0]).signin, ENTRY);
  assert.equal(logs.length, 1);
});

test('the entry the app builds has only fields the function takes', () => {
  const dart = readFileSync(new URL('../../lib/core/diag/sign_in_log.dart', import.meta.url), 'utf8');
  const built = [...dart.slice(dart.indexOf('  return {')).matchAll(/^ {4}'(\w+)':/gm)].map((m) => m[1]);
  assert.deepEqual(built.sort(), Object.keys(ENTRY).sort());
});

test('POST only', async () => {
  for (const method of ['GET', 'PUT', 'DELETE', 'PATCH']) assert.equal(await send(ENTRY, { method }), 405);
});

test('from the app\'s own origins only', async () => {
  for (const origin of ['https://pointer-staging.web.app', 'http://localhost:5000', 'http://127.0.0.1:5001']) {
    assert.equal(await send(ENTRY, { origin }), 204, origin);
  }
  for (const origin of [null, 'null', 'https://example.com', 'https://pointer-bits-pilani.pages.dev.example.com', 'http://localhost.example.com', 'https://localhost:5000']) {
    assert.equal(await send(ENTRY, { origin }), 403, String(origin));
  }
});

test('bad JSON, other fields and wrong types are refused and not logged', async () => {
  const bad = ['', '{', 'null', '[]', '5', {}, { ...ENTRY, extra: 1 }, { ...ENTRY, outcome: 'maybe' }, { ...ENTRY, ms: '5' }, { ...ENTRY, ms: -1 },
    { ...ENTRY, stage: 'x'.repeat(41) }, { ...ENTRY, ua: { a: 1 } }, { ...ENTRY, standalone: 'no' }, '{"outcome":"ok","stage":"done","__proto__":{"a":1}}'];
  for (const b of bad) assert.equal(await send(b), 400, JSON.stringify(b));
  assert.equal(logs.length, 0);
});

test('a long body is refused, whatever length it claims', async () => {
  assert.equal(await send('x'.repeat(5000)), 413);
  assert.equal(await send(ENTRY, { headers: { 'Content-Length': '99999' } }), 413);
  assert.equal(await send('é'.repeat(3000)), 413); // bytes, not characters
});

test('30 a minute per address, then a wait; other addresses are not held up', async (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: 1_000_000 });
  for (let i = 0; i < 30; i++) assert.equal(await send(ENTRY), 204);
  assert.equal(await send(ENTRY), 429);
  assert.equal(await send(ENTRY, { ip: '10.0.0.2' }), 204);
  t.mock.timers.tick(60_000);
  assert.equal(await send(ENTRY), 204);
});

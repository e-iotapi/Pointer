// node --test tools/e2e/sentinel.test.mjs (the parallel persona pool and the walk's target filter)
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { derivePersonaSeed, isAccessibilityPlaceholder, mergeRuns, parseArgs, resolveConcurrency, runPool, sortFindings } from './sentinel.mjs';

test('isAccessibilityPlaceholder matches only Flutter\'s "Enable accessibility" placeholder', () => {
  for (const l of ['Enable accessibility', '  enable accessibility  ', 'ENABLE ACCESSIBILITY']) assert.equal(isAccessibilityPlaceholder(l), true, l);
  for (const l of ['Evals', 'Settings', 'Accessibility settings', 'Enable accessibility now', '', null]) assert.equal(isAccessibilityPlaceholder(l), false, String(l));
});

test('resolveConcurrency: explore is always 1; readonly defaults to 3 on CI, 2 here, or what was asked', () => {
  assert.equal(resolveConcurrency({ mode: 'explore', requested: 4, isCi: true }), 1);
  assert.equal(resolveConcurrency({ mode: 'explore', isCi: false }), 1);
  assert.equal(resolveConcurrency({ mode: 'readonly', isCi: true }), 3);
  assert.equal(resolveConcurrency({ mode: 'readonly', isCi: false }), 2);
  assert.equal(resolveConcurrency({ mode: 'readonly', requested: 5, isCi: false }), 5);
  assert.equal(resolveConcurrency({ mode: 'readonly', requested: '1', isCi: true }), 1);
  for (const bad of [0, -2, 'x', '', null, Infinity, 'Infinity']) assert.equal(resolveConcurrency({ mode: 'readonly', requested: bad, isCi: false }), 2, String(bad));
  assert.equal(parseArgs(['--mode', 'explore', '--concurrency', '4']).concurrency, 1);
  assert.equal(parseArgs(['--mode', 'readonly', '--concurrency', '4']).concurrency, 4);
});

test('derivePersonaSeed is deterministic, distinct per persona and per base seed, a 32-bit unsigned int', () => {
  assert.equal(derivePersonaSeed(42, 'cr'), derivePersonaSeed(42, 'cr'));
  assert.notEqual(derivePersonaSeed(42, 'cr'), derivePersonaSeed(42, 'admin'));
  assert.notEqual(derivePersonaSeed(42, 'cr'), derivePersonaSeed(43, 'cr'));
  const s = derivePersonaSeed(4294967295, 'student_full@desktop');
  assert.ok(Number.isInteger(s) && s >= 0 && s < 2 ** 32);
});

test('runPool keeps at most n running and returns results in input order', async () => {
  let live = 0, peak = 0;
  const out = await runPool([30, 5, 20, 1, 10], 2, async (ms, i) => {
    peak = Math.max(peak, ++live);
    await new Promise((r) => setTimeout(r, ms));
    live--;
    return i;
  });
  assert.equal(peak, 2);
  assert.deepEqual(out, [0, 1, 2, 3, 4]);
});

test('mergeRuns folds personas in --personas order, whatever finished first; findings sort stably', () => {
  const samples = (o) => ({ bootMs: null, nav: [], reload: [], action: [], longTasks: [], transferBytes: 0, requestCount: 0, heapBytes: null, pointerPerf: null, ...o });
  const f = (fp, persona, severity = 'P2', route = '/home') => [fp, { fingerprint: fp, persona, severity, route, occurrences: 1 }];
  const runOf = (findings, s, notes = []) => ({ findings: new Map(findings), notes, samples: samples(s) });
  const into = runOf([], {});
  const history = { visits: { 'cr|/home|(route@desktop)': { count: 1, last: 'a' } } };
  mergeRuns(into, history, [
    { persona: 'cr', run: runOf([f('b', 'cr'), f('a', 'cr', 'P1')], { bootMs: 900, nav: [1], heapBytes: 5, transferBytes: 10, requestCount: 2 }, ['cr note']),
      visits: { 'cr|/home|(route@desktop)': { count: 2, last: 'b' }, 'admin|/x|y': { count: 9, last: 'stale copy' } } },
    { persona: 'admin', run: runOf([['b', { ...f('b', 'admin')[1], screenshot: 'shots/b.png' }]], { bootMs: 700, nav: [2], heapBytes: 9, transferBytes: 5, requestCount: 1 }, ['admin note']),
      visits: { 'admin|/x|y': { count: 1, last: 'c' } } },
  ]);
  assert.equal(into.findings.get('b').persona, 'cr');
  assert.equal(into.findings.get('b').occurrences, 2);
  assert.equal(into.findings.get('b').screenshot, 'shots/b.png'); // the persona that claimed the file lends its shot
  assert.deepEqual(into.notes, ['cr note', 'admin note']);
  assert.deepEqual([into.samples.bootMs, into.samples.nav, into.samples.heapBytes, into.samples.transferBytes, into.samples.requestCount], [900, [1, 2], 9, 15, 3]);
  assert.deepEqual(history.visits, { 'cr|/home|(route@desktop)': { count: 2, last: 'b' }, 'admin|/x|y': { count: 1, last: 'c' } });
  const sorted = sortFindings([f('z', 'cr', 'P2', '/a')[1], f('y', 'cr', 'P2', '/b')[1], f('x', 'cr', 'P2', '/a')[1], f('w', 'cr', 'P0', '/z')[1]]);
  assert.deepEqual(sorted.map((x) => x.fingerprint), ['w', 'x', 'z', 'y']);
});

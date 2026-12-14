import assert from 'node:assert/strict';
import { test } from 'node:test';

import { carryProfIds, checkTimetable } from './checks.mjs';

const sec = (ty, no, o = {}) => ({ ty, no, prof: ['A B'], slots: [{ d: 1, s: 540, e: 590 }], room: 'C101', ...o });
const doc = (courses) => ({ courses: Object.fromEntries(Object.entries(courses).map(([id, sec]) => [id, { t: id, sec }])) });
const base = () => doc({ 'CS F111': [sec('L', 1)], 'CS F112': [sec('L', 1, { room: 'C102' })] });
const run = (o = {}) => checkTimetable({ doc: base(), campus: 'goa', sem: '2026-1', catalogIds: new Set(['CS F111', 'CS F112']), ...o });
const level = (r, id) => r.checks.find((c) => c.id === id)?.level;

test('a clean timetable can publish; times is ok', () => {
  const r = run();
  assert.equal(r.canPublish, true);
  assert.equal(level(r, 'times'), 'ok');
  assert.deepEqual(r.diff, { added: 2, removed: 0, changed: 0 });
});
test('errors: empty, campus, sem, older', () => {
  assert.equal(level(run({ doc: doc({}) }), 'empty'), 'error');
  assert.equal(level(run({ pdf: { campus: 'pilani' } }), 'campus'), 'error');
  assert.equal(level(run({ pdf: { sem: '2025-2' } }), 'sem'), 'error');
  assert.equal(level(run({ liveSem: '2026-2' }), 'older'), 'error');
  assert.equal(run({ liveSem: '2026-1' }).canPublish, true); // a replacement
  assert.equal(run({ pdf: { campus: 'pilani' } }).canPublish, false);
});
test('unreadable rows are fix items with raw text; the report does not block (T-3)', () => {
  const r = run({ unparsed: [{ page: 1, line: 2, text: 'CS F1 junk', why: 'x' }] });
  assert.equal(level(r, 'unparsed'), 'fix');
  assert.deepEqual(r.fix, [{ page: 1, line: 2, text: 'CS F1 junk', why: 'x' }]);
  assert.equal(r.canPublish, true);
});
test('warnings do not block', () => {
  const r = run({ conflicts: [{ id: 'CS F111', field: 'compre' }], catalogIds: new Set() });
  for (const id of ['conflicts', 'catalogue']) assert.equal(level(r, id), 'warn');
  assert.equal(r.canPublish, true);
});
test('unparsed lists at most 20 and counts the rest', () => {
  const u = Array.from({ length: 25 }, (_, i) => ({ page: 1, line: i, why: 'x' }));
  const d = run({ unparsed: u }).checks.find((c) => c.id === 'unparsed').detail;
  assert.equal(d.length, 21);
});
test('fewer, clash, norooms, notimes, times', () => {
  const live = doc(Object.fromEntries(Array.from({ length: 10 }, (_, i) => [`CS F${100 + i}`, [sec('L', 1)]])));
  assert.equal(level(run({ live }), 'fewer'), 'warn');
  const clash = doc({ 'CS F111': [sec('L', 1)], 'CS F112': [sec('L', 1, { room: 'C101', slots: [{ d: 1, s: 560, e: 620 }] })] });
  assert.equal(level(run({ doc: clash }), 'clash'), 'warn');
  const odd = doc({ 'CS F111': [sec('L', 1, { room: undefined, slots: [] }), sec('L', 2, { slots: [{ d: 2, s: 300, e: 360 }] })] });
  const r = run({ doc: odd });
  assert.equal(level(r, 'norooms'), 'warn');
  assert.equal(level(r, 'notimes'), 'warn');
  assert.equal(level(r, 'times'), 'warn');
});
test('diff counts added, removed, changed', () => {
  const live = doc({ 'CS F111': [sec('L', 1, { room: 'X1' })], 'CS F999': [sec('L', 1)] });
  assert.deepEqual(run({ live }).diff, { added: 1, removed: 1, changed: 1 });
});
test('carryProfIds keeps ids on equal prof and drops them on a changed one', () => {
  const live = doc({ 'CS F111': [sec('L', 1, { profIds: ['p1'] }), sec('T', 1, { profIds: ['p2'] })] });
  const d = doc({ 'CS F111': [sec('L', 1), sec('T', 1, { prof: ['Other'] })] });
  carryProfIds(d, live);
  assert.deepEqual(d.courses['CS F111'].sec[0].profIds, ['p1']);
  assert.equal(d.courses['CS F111'].sec[1].profIds, undefined);
});
test('section warnings carry item keys; a fixed section drops out of them', () => {
  const d = doc({ 'CS F111': [sec('L', 1, { room: undefined, slots: [] }), sec('L', 2, { slots: [{ d: 2, s: 300, e: 360 }] })], 'CS F112': [sec('L', 1, { room: 'C101', slots: [{ d: 1, s: 560, e: 620 }] })], 'CS F113': [sec('L', 1)] });
  const items = (r, id) => r.checks.find((c) => c.id === id)?.items;
  const r = run({ doc: d, conflicts: [{ id: 'CS F113', field: 'compre' }] });
  assert.deepEqual(items(r, 'norooms'), ['CS F111|L1']);
  assert.deepEqual(items(r, 'notimes'), ['CS F111|L1']);
  assert.deepEqual(items(r, 'times'), ['CS F111|L2']);
  assert.deepEqual(items(r, 'clash'), ['CS F112|L1', 'CS F113|L1']);
  assert.deepEqual(items(r, 'conflicts'), ['CS F113|L1']);
  assert.deepEqual(items(r, 'catalogue'), []);
  d.courses['CS F111'].sec[0].room = 'D1'; d.courses['CS F111'].sec[0].slots = [{ d: 3, s: 540, e: 590 }];
  assert.equal(level(run({ doc: d }), 'norooms'), undefined);
  assert.equal(level(run({ doc: d }), 'notimes'), undefined);
});

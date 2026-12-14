import assert from 'node:assert/strict';
import { test } from 'node:test';

import { extract, pack, semOf } from './web_api.mjs';

const cover = [[1, 10, 10, 50, 'BIRLA INSTITUTE GOA CAMPUS'], [1, 10, 20, 50, 'TIMETABLE FIRST SEMESTER 2026 -2027'], [1, 10, 30, 50, 'x']];
const items = JSON.stringify({ width: 800, items: cover });

test('semOf reads the semester from the cover', () => {
  assert.equal(JSON.parse(semOf(items)), '2026-1');
  assert.equal(JSON.parse(semOf(JSON.stringify([[1, 0, 0, 5, 'SECOND SEMESTER 2025']]))), '2025-2');
  assert.equal(JSON.parse(semOf('nope')), null);
});
test('extract returns the cover hint, a marker 0 doc and chunks; an empty table is an error check', () => {
  const r = JSON.parse(extract(items, 'goa', '2026-1', null, '[]'));
  assert.equal(r.ok, true);
  assert.deepEqual(r.pdf, { campus: 'goa', sem: '2026-1' });
  assert.equal(r.doc.marker, 0);
  assert.ok(Array.isArray(r.chunks));
  assert.equal(r.report.canPublish, false);
});
test('bad input gives ok:false and never throws', () => {
  const r = JSON.parse(extract('not json', 'goa', '2026-1'));
  assert.equal(r.ok, false);
  assert.ok(r.error);
});
test('pack re-packs a course map under the byte limit', () => {
  const big = (id) => [id, { t: 'x'.repeat(500_000), sec: [] }];
  const courses = Object.fromEntries([big('AAA F1'), big('AAA F2'), big('BBB F1')]);
  const r = JSON.parse(pack(JSON.stringify(courses)));
  assert.equal(r.ok, true);
  assert.equal(r.chunks.length, 3);
  assert.equal(Object.keys(Object.assign({}, ...r.chunks)).length, 3);
  assert.equal(JSON.parse(pack('nope')).ok, false);
});

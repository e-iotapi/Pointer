import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';

import { dest, FILES, HEADER } from './sync_web.mjs';

const here = path.dirname(new URL(import.meta.url).pathname);
for (const f of FILES) {
  test(`web/tt/${f} is the generated copy (run node tools/timetable/sync_web.mjs)`, () => {
    assert.equal(readFileSync(path.join(dest, f), 'utf8'), HEADER + readFileSync(path.join(here, f), 'utf8'));
  });
}

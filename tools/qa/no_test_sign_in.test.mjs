// .github/scripts/no_test_sign_in.sh: the check that keeps the test sign-in out of production.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT = fileURLToPath(new URL('../../.github/scripts/no_test_sign_in.sh', import.meta.url));
const read = (p) => readFileSync(new URL(`../../${p}`, import.meta.url), 'utf8');
const check = (files) => {
  const dir = mkdtempSync(join(tmpdir(), 'build-'));
  for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, name), text);
  return spawnSync('bash', [SCRIPT, dir], { encoding: 'utf8' });
};
// Words a real build has that look close.
const CLEAN = 'a="student";b="contributor";c="Sign-in failed: ";d="@goa.bits-pilani.ac.in";e="president"';
const marks = [...read('.github/scripts/no_test_sign_in.sh').match(/marks=\((.*)\)/)[1].matchAll(/'([^']+)'/g)].map((m) => m[1]);

test('a clean build passes, its parts and source maps included', () => {
  const r = check({ 'main.dart.js': CLEAN, 'main.dart.js_1.part.js': CLEAN, 'main.dart.js.map': 'student_full' });
  assert.equal(r.status, 0, r.stderr);
  assert.match(r.stdout, /ok \(2 files\)/);
});

test('each mark fails the build, in the main file and in a deferred part', () => {
  assert.ok(marks.length >= 5);
  for (const m of marks) {
    for (const f of ['main.dart.js', 'main.dart.js_12.part.js']) {
      const r = check({ 'main.dart.js': CLEAN, [f]: `${CLEAN};x="${m}"` });
      assert.equal(r.status, 1, `${m} in ${f}`);
      assert.ok(r.stderr.includes(f) && r.stderr.includes(m), r.stderr);
    }
  }
});

test('no build to read is a failure, not a pass', () => {
  assert.equal(check({}).status, 2);
  assert.equal(check({ 'main.dart.js': '' }).status, 2);
  assert.notEqual(spawnSync('bash', [SCRIPT]).status, 0);
});

test('every mark is still text of the test sign-in, so the check cannot go stale', () => {
  const src = ['lib/core/env/test_accounts.g.dart', 'lib/core/env/test_sign_in.dart', 'lib/main.dart'].map(read).join('\n');
  for (const m of marks) assert.ok(src.includes(m), `${m} is in no test sign-in source`);
});

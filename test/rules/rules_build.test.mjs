// tools/rules/build.mjs: --check and the part-file guards. Runs on a temp copy; no emulator.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const repo = new URL('../../', import.meta.url).pathname;
const node = (script, args = [], cwd) => spawnSync(process.execPath, [script, ...args], { cwd, encoding: 'utf8' });

function copy() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'rules-build-'));
  fs.mkdirSync(path.join(tmp, 'tools/rules'), { recursive: true });
  fs.copyFileSync(path.join(repo, 'tools/rules/build.mjs'), path.join(tmp, 'tools/rules/build.mjs'));
  fs.cpSync(path.join(repo, 'firestore'), path.join(tmp, 'firestore'), { recursive: true });
  fs.copyFileSync(path.join(repo, 'firestore.rules'), path.join(tmp, 'firestore.rules'));
  return { tmp, run: (...a) => node(path.join(tmp, 'tools/rules/build.mjs'), a, os.tmpdir()), rm: () => fs.rmSync(tmp, { recursive: true, force: true }) };
}
const part = (tmp, prefix) => path.join(tmp, 'firestore/rules', fs.readdirSync(path.join(tmp, 'firestore/rules')).find((f) => f.startsWith(prefix)));

test('the committed repo passes --check', () => {
  const r = node(path.join(repo, 'tools/rules/build.mjs'), ['--check'], os.tmpdir());
  assert.equal(r.status, 0, r.stderr);
});

test('a part edit fails --check with a line number and writes nothing', () => {
  const c = copy();
  try {
    fs.appendFileSync(part(c.tmp, '16'), '// x\n');
    const before = fs.readFileSync(path.join(c.tmp, 'firestore.rules'), 'utf8');
    const r = c.run('--check');
    assert.equal(r.status, 1);
    assert.match(r.stderr, /first difference at line \d+/);
    assert.equal(fs.readFileSync(path.join(c.tmp, 'firestore.rules'), 'utf8'), before);
  } finally { c.rm(); }
});

test('a one-byte edit of firestore.rules fails --check; a build repairs it', () => {
  const c = copy();
  try {
    fs.appendFileSync(path.join(c.tmp, 'firestore.rules'), ' ');
    assert.equal(c.run('--check').status, 1);
    assert.equal(c.run().status, 0);
    assert.equal(c.run('--check').status, 0);
  } finally { c.rm(); }
});

test('a bad name, a gap, or a bad argument exits 2', () => {
  let c = copy();
  try {
    fs.renameSync(part(c.tmp, '04'), path.join(c.tmp, 'firestore/rules/3_bad.rules'));
    assert.equal(c.run('--check').status, 2);
  } finally { c.rm(); }
  c = copy();
  try {
    fs.rmSync(part(c.tmp, '05'));
    assert.equal(c.run('--check').status, 2);
    assert.equal(c.run('--nope').status, 2);
  } finally { c.rm(); }
});

test('a part with CR or no trailing newline exits 2', () => {
  for (const edit of [(s) => s.replace('\n', '\r\n'), (s) => s.trimEnd()]) {
    const c = copy();
    try {
      const p = part(c.tmp, '08');
      fs.writeFileSync(p, edit(fs.readFileSync(p, 'utf8')));
      assert.equal(c.run('--check').status, 2);
    } finally { c.rm(); }
  }
});

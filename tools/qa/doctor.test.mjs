import test from 'node:test';
import assert from 'node:assert/strict';
import { ensureHooks, parseVersion, parseToolchain, runChecks, capabilities, brief, table } from './doctor.mjs';

const outs = {
  flutter: 'Flutter 3.47.5 • channel stable • https://github.com/flutter/flutter.git',
  dart: 'Dart SDK version: 3.9.0 (stable)',
  node: 'v22.11.0',
  java: 'openjdk version "21.0.2" 2024-01-16\nOpenJDK Runtime Environment',
  firebase: '15.1.0',
};
const fake = (over = {}) => ({
  home: '/h',
  run: (cmd, args) => over[cmd] !== undefined ? over[cmd] : cmd === 'git' ? (args[0] === 'config' ? '.githooks\n' : 'abc\n') : outs[cmd],
  glob: () => true,
  writable: () => true,
  exists: () => true,
});
const want = { flutter: '3.47.5', java: '21', node: '22' };

test('parseVersion', () => {
  for (const [t, v] of [['flutter', '3.47.5'], ['dart', '3.9.0'], ['node', '22.11.0'], ['java', '21.0.2'], ['firebase', '15.1.0']]) assert.equal(parseVersion(t, outs[t]), v);
  assert.equal(parseVersion('java', 'garbage'), null);
});
test('parseToolchain', () => {
  assert.deepEqual(parseToolchain('[toolchain]\nflutter = "3.47.5" # x\njava = "21"\nnode = "22"\n[budget]\nnode="1"'), want);
});
test('healthy env: all tiers can run', () => {
  const rows = runChecks(fake(), want);
  assert.ok(rows.every((r) => r.ok), JSON.stringify(rows.filter((r) => !r.ok)));
  assert.ok(capabilities(rows).every((c) => c.ok));
  assert.match(brief(rows, capabilities(rows)), /^doctor: ok/);
});
test('wrong flutter and no java: reasons given', () => {
  const rows = runChecks(fake({ java: null, flutter: 'Flutter 3.40.0 •' }), want);
  const caps = Object.fromEntries(capabilities(rows).map((c) => [c.tier, c]));
  assert.equal(caps['T0-dart'].ok, false);
  assert.match(caps['T0-dart'].reason, /flutter/);
  assert.equal(caps['T0-node'].ok, true);
  assert.match(caps['T1-rules'].reason, /java/);
  assert.match(brief(rows, capabilities(rows)), /flutter \(3\.40\.0, want 3\.47\.5\)/);
});
test('unwritable ~/.config prints the export line, hooksPath unset fails', () => {
  const e = fake({ git: '' });
  e.writable = () => false;
  const rows = runChecks(e, want);
  assert.match(table(rows, capabilities(rows)), /export XDG_CONFIG_HOME=\/tmp/);
  assert.equal(rows.find((r) => r.name === 'hooksPath').ok, false);
  assert.match(brief(rows, capabilities(rows)), /XDG_CONFIG_HOME=\/tmp/);
});
test('missing origin/master blocks T2 and T4 only', () => {
  const e = fake();
  const run = e.run;
  e.run = (c, a) => (c === 'git' && a[0] === 'rev-parse' ? null : run(c, a));
  const caps = Object.fromEntries(capabilities(runChecks(e, want)).map((c) => [c.tier, c.ok]));
  assert.deepEqual([caps.T2, caps.T3, caps.T4], [false, true, false]);
});

test('ensureHooks sets core.hooksPath only when unset', () => {
  let n = 0;
  assert.match(ensureHooks({ run: () => '\n' }, () => n++), /set it to \.githooks/);
  assert.equal(n, 1);
  assert.equal(ensureHooks({ run: () => null }, () => n++) !== null, true);
  assert.equal(ensureHooks({ run: () => '.githooks\n' }, () => n++), null);
  assert.equal(n, 2);
});

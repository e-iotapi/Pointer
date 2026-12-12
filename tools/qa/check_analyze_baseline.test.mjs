// tools/check_analyze_baseline.mjs: an empty or crashed analyze log fails; a clean run and the baseline pass.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';

const run = (input) => spawnSync('node', ['tools/check_analyze_baseline.mjs'], { input, encoding: 'utf8' }).status;
const issue = (loc, rule) => `  info • msg • ${loc} • ${rule}\n`;

test('empty log fails', () => assert.equal(run(''), 1));
test('"No issues found" passes', () => assert.equal(run('Analyzing...\nNo issues found!\n'), 0));
test('a baseline issue passes', () =>
  assert.equal(run(issue('test/semester/edit_course_test.dart:11:21', 'prefer_interpolation_to_compose_strings') + '1 issue found.\n'), 0));
test('a new issue fails', () =>
  assert.equal(run(issue('lib/new.dart:1:1', 'empty_catches') + '1 issue found.\n'), 1));
test('one more than the baseline count fails', () =>
  assert.equal(run(issue('test/semester/edit_course_test.dart:11:21', 'prefer_interpolation_to_compose_strings').repeat(2) + '2 issues found.\n'), 1));

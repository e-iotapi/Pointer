// Seeded stateful fuzzing for the journeys: a seed makes a sequence of
// actions, `execute` runs one sequence from a fresh boot and throws when an
// invariant breaks, and a failing sequence is shrunk to a minimal one that
// still fails before the test fails with it.
//   FUZZ_SEED=<int> FUZZ_STEPS=<int> flutter test -t fuzz
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

int fuzzSeed(int fallback) =>
    int.tryParse(Platform.environment['FUZZ_SEED'] ?? '') ?? fallback;

int fuzzSteps(int fallback) =>
    int.tryParse(Platform.environment['FUZZ_STEPS'] ?? '') ?? fallback;

/// The shortest sub-sequence of [failing] that [fails] still accepts,
/// removing chunks from half the length down to single actions (ddmin).
/// Stops after [budget] runs, returning the best found.
Future<List<A>> shrink<A>(
  List<A> failing,
  Future<bool> Function(List<A>) fails, {
  int budget = 40,
}) async {
  var best = failing;
  var runs = 0;
  var chunk = best.length ~/ 2;
  while (chunk >= 1 && runs < budget) {
    var removed = false;
    for (var at = 0; at + chunk <= best.length && runs < budget;) {
      final candidate = [...best.sublist(0, at), ...best.sublist(at + chunk)];
      runs++;
      if (candidate.isNotEmpty && await fails(candidate)) {
        best = candidate;
        removed = true;
      } else {
        at += chunk;
      }
    }
    if (!removed) chunk ~/= 2;
  }
  return best;
}

/// Runs [steps] actions made by [gen] from [seed] through [execute]. On a
/// failure, shrinks the sequence, writes
/// `build/qa/journeys/failures/<flow>_repro.json` and fails with the repro.
Future<void> runFuzz<A>({
  required String flow,
  required int seed,
  required int steps,
  required A Function(Random r, int i) gen,
  required Future<void> Function(List<A> actions) execute,
  String Function(A a)? describe,
}) async {
  final r = Random(seed);
  final actions = [for (var i = 0; i < steps; i++) gen(r, i)];
  String show(A a) => describe?.call(a) ?? '$a';
  Object? first;
  try {
    await execute(actions);
    return;
  } catch (e) {
    first = e;
  }
  final cause = _cause(first);
  JourneyHarness.quiet = true;
  final List<A> minimal;
  try {
    minimal = await shrink(actions, (c) async {
      try {
        await execute(c);
        return false;
      } catch (e) {
        return _cause(e) == cause;
      }
    });
  } finally {
    JourneyHarness.quiet = false;
  }
  final repro = {
    'flow': flow,
    'seed': seed,
    'steps': steps,
    'cause': cause,
    'failure': '$first'.split('\n').take(12).join('\n'),
    'minimal': [for (final a in minimal) show(a)],
    'replay': 'FUZZ_SEED=$seed FUZZ_STEPS=$steps flutter test -t fuzz',
  };
  final out = File('build/qa/journeys/failures/${flow}_repro.json');
  out.parent.createSync(recursive: true);
  out.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(repro));
  debugPrint(
    '======== FUZZ REPRO: $flow (seed $seed) ========\n'
    'CAUSE: $cause\n'
    'MINIMAL (${minimal.length} of ${actions.length}):\n'
    '  ${minimal.map(show).join('\n  ')}\n'
    'REPORT: ${out.path}',
  );
  throw TestFailure(
    '$flow fuzz failed ($cause), minimal repro of ${minimal.length}: '
    '${minimal.map(show).join(' ; ')}\n$first',
  );
}

/// The failure class: the harness's CLASS, else the error type.
String _cause(Object? e) =>
    RegExp(
      r'^([A-Z_]+) in "',
    ).firstMatch(e is TestFailure ? e.message ?? '' : '$e')?.group(1) ??
    e.runtimeType.toString();

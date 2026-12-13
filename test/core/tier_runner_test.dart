import 'dart:async';

import 'package:cgpa_calculator/core/prefetch/prefetch.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(resetPrefetch);

  test('levelsOf groups by tier 2, 3, 4 in order; always three levels', () {
    final ran = <String>[];
    DataJob j(String id, int t) => DataJob(id, t, () async => ran.add(id));
    final levels = levelsOf([j('d', 4), j('a', 2), j('b', 2)]);
    expect([for (final l in levels) l.length], [2, 0, 1]);
  });

  test('unmoved drops a job whose marker has not moved', () async {
    final ran = <String>[];
    DataJob j(String id, {String? m}) =>
        DataJob(id, 2, () async => ran.add(id), markerPath: m);
    final levels = levelsOf([
      j('moved', m: 'reviews'),
      j('same', m: 'timetable'),
      j('none'),
    ], unmoved: (x) => x.markerPath == 'timetable');
    await Future.wait(levels.first.map((f) => f()));
    expect(ran, ['moved', 'none']);
  });

  test('runDataJobs runs tiers in order, drops failures, runs once', () async {
    final ran = <String>[];
    DataJob j(String id, int t, {bool boom = false}) =>
        DataJob(id, t, () async {
          ran.add(id);
          if (boom) throw StateError(id);
          return null;
        });
    final jobs = [j('l4', 4), j('l3', 3, boom: true), j('l2', 2), j('l4b', 4)];
    await runDataJobs(
      jobs,
      delay: Duration.zero,
      gap: Duration.zero,
      online: () => true,
    );
    expect(ran, ['l2', 'l3', 'l4', 'l4b']);
    await runDataJobs(jobs, delay: Duration.zero, online: () => true);
    expect(ran.length, 4);
  });

  test('no jobs does nothing and keeps the session run', () async {
    await runDataJobs(const [], delay: Duration.zero, online: () => true);
    final ran = <String>[];
    await runDataJobs(
      [DataJob('x', 2, () async => ran.add('x'))],
      delay: Duration.zero,
      online: () => true,
    );
    expect(ran, ['x']);
  });

  test('offline waits for the network, then runs', () async {
    final up = StreamController<bool>();
    final ran = <String>[];
    final f = runDataJobs(
      [DataJob('x', 2, () async => ran.add('x'))],
      delay: Duration.zero,
      online: () => false,
      onlineChanges: up.stream,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ran, isEmpty);
    up.add(true);
    await f;
    expect(ran, ['x']);
  });
}

// A5 quota guard and A6 calm switch (docs/topics/04_quota_and_perf.md).
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/load/quota_guard.dart';
import 'package:cgpa_calculator/core/prefetch/prefetch.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

final _spent = FirebaseException(
  plugin: 'cloud_firestore',
  code: 'resource-exhausted',
);

void main() {
  setUp(() {
    resetPrefetch();
    quotaGuard.reset();
    calmMode.value = false;
  });

  test('resource-exhausted latches the cooldown, then it lapses', () {
    var t = DateTime(2026, 12, 25);
    final g = QuotaGuard(cooldown: const Duration(minutes: 5), now: () => t);
    expect(g.note(Exception('other')), isFalse);
    expect(g.paused, isFalse);
    expect(g.note(_spent), isTrue);
    expect(g.paused, isTrue);
    expect(g.busy.value, isTrue);
    t = t.add(const Duration(minutes: 5));
    expect(g.paused, isFalse);
    expect(g.busy.value, isFalse);
  });

  test('problem says the plain message and pauses background work', () {
    expect(problem(_spent), busyMessage);
    expect(backgroundPaused, isTrue);
  });

  test('prefetch skips its jobs during the cooldown (cache untouched)', () {
    fakeAsync((f) {
      final log = <String>[];
      runPrefetch(
        [
          [() async => throw _spent],
          [() async => log.add('next')],
        ],
        delay: Duration.zero,
        online: () => true,
      );
      f.flushMicrotasks();
      f.elapse(Duration.zero);
      expect(quotaGuard.paused, isTrue);
      expect(log, isEmpty);
    });
  });

  test('calm: true skips prefetch; false runs it', () {
    for (final calm in [true, false]) {
      resetPrefetch();
      calmMode.value = calm;
      fakeAsync((f) {
        final log = <String>[];
        runPrefetch(
          [
            [() async => log.add('a')],
          ],
          delay: Duration.zero,
          online: () => true,
        );
        f.elapse(Duration.zero);
        expect(log, calm ? isEmpty : ['a']);
      });
    }
  });

  group('heads calm field', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_calm');
      Hive.init(dir.path);
      await openSharedCache();
    });
    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('absent means false; true sets calmMode', () async {
      expect(Head.fromMap({}).calm, isFalse);
      expect(Head.fromMap(Head.fromMap({'calm': true}).toMap()).calm, isTrue);
      final db = FakeFirebaseFirestore();
      await db.doc('heads/goa').set({'catalog': 1});
      await db.doc('heads/pilani').set({'calm': true});
      await headFor('goa', db: db, worker: (_) async => null);
      expect(calmMode.value, isFalse);
      await headFor('pilani', db: db, worker: (_) async => null);
      expect(calmMode.value, isTrue);
    });
  });
}

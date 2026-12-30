// SYNC-10: how Sync.push, Sync.pullLive and Sync.init (lib/sync.dart) behave
// when they overlap. The fake Firestore can hold a push open, and logs the
// order the server sees things in.
import 'dart:async';
import 'dart:io';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// Logs `push` / `pushed` around each transaction push and `pull` for each
/// pull check. While [gate] is set, a push waits on it before it writes.
class _GatedFirestore extends FakeFirebaseFirestore {
  final log = <String>[];
  Completer<void>? gate;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    log.add('push');
    await gate?.future;
    final r = await super.runTransaction(transactionHandler);
    log.add('pushed');
    return r;
  }

  /// Sync looks the collection up only for the pull check, once init is done.
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (path == 'users') log.add('pull');
    return super.collection(path);
  }
}

void main() {
  late Directory dir;
  late _GatedFirestore db;
  Box settings() => Hive.box('settingsBox');
  Box meta() => Hive.box('syncMeta');

  Future<Map<String, dynamic>> server([String uid = 'u1']) async =>
      (await db.doc('users/$uid').get()).data()!;

  /// Lets every event that can run without the gate run.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  /// A local edit, seen by the watch listener.
  Future<void> edit(int batch) async {
    await settings().put('batch', batch);
    await Future<void>.delayed(Duration.zero);
  }

  /// Another device writes [batch] at the next rev.
  Future<void> otherDevice(int batch) async {
    final d = await server();
    await db.doc('users/u1').set({
      ...d,
      'rev': (d['rev'] as int) + 1,
      'data': (d['data'] as String).replaceAll('"batch",24', '"batch",$batch'),
    });
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_sync_race');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
    Sync.db = db = _GatedFirestore();
    await Sync.init('u1');
    await edit(24);
    await Sync.push();
    expect(Sync.hasUnsynced, isFalse);
    await meta().put('v1ok', false); // pushes take the transaction, so the gate
    db.log.clear();
  });

  tearDown(() async {
    if (!(db.gate?.isCompleted ?? true)) db.gate!.complete();
    await Sync.stop();
    Sync.db = null;
    Sync.hasConflictBackup.value = false;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  group('pullLive', () {
    test('waits for a push in flight, then pulls', () async {
      await edit(30);
      db.gate = Completer();
      final push = Sync.push();
      var done = false;
      final live = Sync.pullLive().whenComplete(() => done = true);
      await settle();
      expect(db.log, ['push']); // held: no pull, no second push
      expect(done, isFalse);
      db.gate!.complete();
      await Future.wait([push, live]);
      expect(db.log, ['push', 'pushed', 'pull']);
      expect(settings().get('batch'), 30);
      expect((await server())['data'], contains('"batch",30'));
    });

    test('an edit made during that push is pushed, not pulled over', () async {
      final rev = (await server())['rev'] as int;
      await edit(30);
      db.gate = Completer();
      final push = Sync.push();
      final live = Sync.pullLive();
      await edit(31); // not in the snapshot being written
      db.gate!.complete();
      await Future.wait([push, live]);
      // The second push is a plain update, which the log does not show.
      expect(db.log, ['push', 'pushed']);
      expect((await server())['rev'], rev + 2);
      expect(settings().get('batch'), 31);
      expect((await server())['data'], contains('"batch",31'));
      expect(Sync.hasUnsynced, isFalse);
    });

    test('pushes first when there are unsynced edits', () async {
      final rev = (await server())['rev'] as int;
      await edit(30);
      expect(Sync.hasUnsynced, isTrue);
      await Sync.pullLive();
      expect(db.log, ['push', 'pushed']);
      expect((await server())['rev'], rev + 1);
      expect((await server())['data'], contains('"batch",30'));
      expect(Sync.hasUnsynced, isFalse);
    });

    test('unsynced edits that lose to another device are backed up', () async {
      await otherDevice(23);
      await edit(30);
      await Sync.pullLive();
      expect(db.log.first, 'push');
      expect(settings().get('batch'), 23); // server wins
      expect(meta().get('backup'), contains('"batch",30'));
      expect(Sync.hasConflictBackup.value, isTrue);
      expect((await server())['data'], contains('"batch",23'));
    });
  });

  test('concurrent pushes join the one in flight', () async {
    final rev = (await server())['rev'] as int;
    await edit(30);
    db.gate = Completer();
    final first = Sync.push();
    await settle();
    final joined = [Sync.push(), Sync.push()];
    for (final p in joined) {
      expect(identical(p, first), isTrue);
    }
    db.gate!.complete();
    await Future.wait([first, ...joined]);
    expect(db.log, ['push', 'pushed']);
    expect((await server())['rev'], rev + 1);
    // The slot is free again: the next edit gets its own write.
    await meta().put('v1ok', false);
    await edit(31);
    await Sync.push();
    expect(db.log, ['push', 'pushed', 'push', 'pushed']);
    expect((await server())['rev'], rev + 2);
  });

  group('init', () {
    Future<void> seedAccount() async {
      await Hive.box<Course>('coursesBox').put(
        'ZZZ F101',
        Course(
          title: 'Course',
          sem: '1-1',
          id: 'ZZZ F101',
          grade1: 9,
          grade2: 8,
          discipline: 'X',
          credits: 3,
          elective: 'none',
        ),
      );
      await Hive.box(
        'marksBox',
      ).put('c1', CourseConfig(courseId: 'ZZZ F101', courseTotal: 200));
      await meta().put('backup', '{}');
      Sync.hasConflictBackup.value = true;
      for (final n in cacheBoxes) {
        await (await Hive.openBox(n)).put('k', 'u1');
      }
      await Hive.box('calendar').close(); // lazy boxes may be closed
      await Sync.stop(); // as sign-out does
    }

    test('with a new uid clears local boxes and account caches', () async {
      await seedAccount();
      final before = await server();
      await Sync.init('u2');
      for (final n in ['settingsBox', 'marksBox']) {
        expect(Hive.box(n).isEmpty, isTrue, reason: n);
      }
      expect(Hive.box<Course>('coursesBox').isEmpty, isTrue);
      expect(Hive.box<Course>('offshootBox').isEmpty, isTrue);
      expect(meta().get('uid'), 'u2');
      expect(meta().containsKey('backup'), isFalse);
      expect(Sync.hasConflictBackup.value, isFalse);
      for (final n in cacheBoxes) {
        expect(
          (await Hive.openBox(n)).get('k'),
          n == 'catalogBox' ? 'u1' : isNull, // the catalogue is everyone's
          reason: n,
        );
      }
      // Nothing of u1's reaches u2's doc, and u1's own is untouched.
      expect((await server('u2'))['data'], isNot(contains('ZZZ F101')));
      expect(await server(), before);
    });

    test('with the same uid keeps them', () async {
      await seedAccount();
      await Sync.init('u1');
      expect(settings().get('batch'), 24);
      expect(Hive.box<Course>('coursesBox').length, 1);
      expect(Hive.box(sharedCacheBoxName).get('k'), 'u1');
      expect(Sync.hasConflictBackup.value, isTrue);
    });
  });
}

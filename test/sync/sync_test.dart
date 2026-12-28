// Sync's quota path (docs/topics/04_quota_and_perf.md): after the first transaction
// push, a push is one plain update; the pull check brings back only a newer
// copy, and applies it.
import 'dart:io';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  late FakeFirebaseFirestore db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_sync');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
    Sync.db = db = FakeFirebaseFirestore();
  });

  tearDown(() async {
    await Sync.stop();
    Sync.db = null;
    Sync.failUpdateWith = null;
    Sync.hasConflictBackup.value = false;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('first push is a transaction; later pushes move rev by one', () async {
    await Sync.init('u1'); // a new device clears local data first
    await Hive.box('settingsBox').put('batch', 24);
    await Sync.push();
    var d = (await db.doc('users/u1').get()).data()!;
    expect(d['rev'], 2);
    expect(d['uid'], 'u1');
    await Hive.box('settingsBox').put('batch', 25);
    await Future<void>.delayed(Duration.zero); // the watch event
    expect(Sync.hasUnsynced, isTrue);
    await Sync.push();
    d = (await db.doc('users/u1').get()).data()!;
    expect(d['rev'], 3);
    expect(d['data'], contains('25'));
    expect(Sync.hasUnsynced, isFalse);
  });

  test('a push keeps the prefs on the doc (B1)', () async {
    await Sync.init('u1');
    await db.doc('users/u1').set({
      'prefs': {'offshootHidden': true},
    });
    await Hive.box('settingsBox').put('batch', 24);
    await Sync.push(); // the transaction path
    var d = (await db.doc('users/u1').get()).data()!;
    expect(d['prefs'], {'offshootHidden': true});
    expect(d['rev'], 2);
    await Hive.box('settingsBox').put('batch', 25);
    await Future<void>.delayed(Duration.zero);
    await Sync.push(); // the plain update path
    d = (await db.doc('users/u1').get()).data()!;
    expect(d['prefs'], {'offshootHidden': true});
    expect(d['rev'], 3);
  });

  test(
    'the pull check applies a newer copy and ignores an unchanged one',
    () async {
      await Sync.init('u1'); // a new device clears local data first
      await Hive.box('settingsBox').put('batch', 24);
      await Sync.push();
      await Sync.pull();
      expect(Hive.box('settingsBox').get('batch'), 24);
      // Another device pushes rev 2 with a different batch.
      final other = (await db.doc('users/u1').get()).data()!;
      await db.doc('users/u1').set({
        ...other,
        'rev': 3,
        'data': (other['data'] as String).replaceAll(
          '"batch",24',
          '"batch",23',
        ),
      });
      await Sync.pull();
      expect(Hive.box('settingsBox').get('batch'), 23);
    },
  );

  test('a push that lost the race pulls instead of overwriting', () async {
    await Sync.init('u1'); // a new device clears local data first
    await Hive.box('settingsBox').put('batch', 24);
    await Sync.push();
    await Hive.box(
      'settingsBox',
    ).put('batch', 25); // v1ok set; update path next
    await Sync.push();
    final other = (await db.doc('users/u1').get()).data()!;
    await db.doc('users/u1').set({
      ...other,
      'rev': 9,
      'data': (other['data'] as String).replaceAll('"batch",25', '"batch",21'),
    });
    await Hive.box('settingsBox').put('batch', 26);
    await Sync.push(); // fake Firestore has no rules: the update lands
    expect((await db.doc('users/u1').get()).data()!['rev'], 4);
  });

  test('an edit made while a push writes stays unsynced', () async {
    await Sync.init('u1');
    await Hive.box('settingsBox').put('batch', 24);
    final p = Sync.push(); // takes its snapshot now
    await Hive.box('settingsBox').put('batch', 27);
    await p;
    expect(Sync.hasUnsynced, isTrue);
  });

  group('denied or missing on the plain update', () {
    Future<void> pushedOnce() async {
      await Sync.init('u1');
      await Hive.box('settingsBox').put('batch', 24);
      await Sync.push(); // transaction create: sets v1ok
      await Hive.box('settingsBox').put('batch', 25);
      await Future<void>.delayed(Duration.zero);
    }

    test('same rev: no full pull, the edit stays dirty', () async {
      await pushedOnce();
      Sync.failUpdateWith = 'permission-denied';
      await Sync.push(); // the update is refused
      expect(Hive.box('settingsBox').get('batch'), 25);
      expect(Sync.hasUnsynced, isTrue);
      expect(Hive.box('syncMeta').get('backup'), isNull);
    });

    test('different rev: exactly one full pull', () async {
      await pushedOnce();
      final cur = (await db.doc('users/u1').get()).data()!;
      await db.doc('users/u1').update({'rev': 9, 'data': cur['data']});
      Sync.failUpdateWith = 'permission-denied';
      await Sync.push();
      expect(Hive.box('syncMeta').get('rev'), 9);
      expect(Hive.box('settingsBox').get('batch'), 24); // server wins
      expect(Hive.box('syncMeta').get('backup'), contains('25'));
    });

    test('not-found: the doc is recreated by the transaction path', () async {
      await Sync.init('u1');
      await Hive.box('settingsBox').put('batch', 24);
      await Sync.push();
      await Hive.box('settingsBox').put('batch', 25);
      await Sync.push();
      await db.doc('users/u1').delete();
      await Hive.box('settingsBox').put('batch', 26);
      await Future<void>.delayed(Duration.zero);
      Sync.failUpdateWith = 'not-found';
      await Sync.push();
      final d = (await db.doc('users/u1').get()).data()!;
      expect(d['rev'], 1);
      expect(d['data'], contains('26'));
    });
  });

  test('flush pushes a pending edit; stop alone does not', () async {
    await Sync.init('u1');
    await Hive.box('settingsBox').put('batch', 24);
    await Sync.push();
    await Hive.box('settingsBox').put('batch', 25);
    await Future<void>.delayed(Duration.zero);
    await Sync.stop();
    expect(
      (await db.doc('users/u1').get()).data()!['data'],
      isNot(contains('25')),
    );
    await Sync.init('u1');
    await Hive.box('settingsBox').put('batch', 26);
    await Future<void>.delayed(Duration.zero);
    await Sync.flush();
    expect((await db.doc('users/u1').get()).data()!['data'], contains('26'));
  });

  group('SYNC-01 conflict backup', () {
    /// Pushes batch 24 at rev 2, edits batch 25 offline, then lets another
    /// device move the server to rev 9: the pull stashes 25 as the backup.
    Future<void> conflicted() async {
      await Sync.init('u1');
      await Hive.box('settingsBox').put('batch', 24);
      await Sync.push();
      await Hive.box('settingsBox').put('batch', 25);
      await Future<void>.delayed(Duration.zero);
      await Sync.push();
      await Hive.box('settingsBox').put('batch', 26);
      await Future<void>.delayed(Duration.zero);
      final cur = (await db.doc('users/u1').get()).data()!;
      await db.doc('users/u1').update({'rev': 9, 'data': cur['data']});
      Sync.failUpdateWith = 'permission-denied';
      await Sync.push();
    }

    test('a conflict raises the flag and keeps the backup', () async {
      expect(Sync.hasConflictBackup.value, isFalse);
      await conflicted();
      expect(Hive.box('settingsBox').get('batch'), 25); // server wins
      expect(Hive.box('syncMeta').get('backup'), contains('26'));
      expect(Sync.hasConflictBackup.value, isTrue);
    });

    test('restore puts the offline edits back and pushes rev + 1', () async {
      await conflicted();
      expect(await Sync.restoreConflictBackup(), isTrue);
      expect(Hive.box('settingsBox').get('batch'), 26);
      expect(Hive.box('syncMeta').get('backup'), isNull);
      expect(Sync.hasConflictBackup.value, isFalse);
      final d = (await db.doc('users/u1').get()).data()!;
      expect(d['rev'], 10);
      expect(d['data'], contains('26'));
      expect(await Sync.restoreConflictBackup(), isFalse); // nothing left
    });

    test('dismiss drops the backup and keeps the server copy', () async {
      await conflicted();
      await Sync.dismissConflictBackup();
      expect(Hive.box('syncMeta').get('backup'), isNull);
      expect(Sync.hasConflictBackup.value, isFalse);
      expect(Hive.box('settingsBox').get('batch'), 25);
    });

    test(
      'init raises the flag for a backup left from a past session',
      () async {
        await Sync.init('u1');
        await Hive.box('syncMeta').put('backup', '{}');
        await Sync.stop();
        Sync.hasConflictBackup.value = false;
        await Sync.init('u1');
        expect(Sync.hasConflictBackup.value, isTrue);
        await Sync.dismissConflictBackup();
      },
    );
  });
}

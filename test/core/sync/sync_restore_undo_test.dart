// SYNC-01 "Restore mine" (lib/sync.dart restoreConflictBackup): the copy a
// restore replaces becomes the new backup, so a second tap undoes the first,
// and a failed restore changes nothing and says so (lib/app/notice_host.dart).
import 'dart:io';

import 'package:cgpa_calculator/app/notice_host.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/sync/sync_diff.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  late FakeFirebaseFirestore db;
  Box meta() => Hive.box('syncMeta');
  Box settings() => Hive.box('settingsBox');

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_sync_undo');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
    Sync.db = db = FakeFirebaseFirestore();
  });

  tearDown(() async {
    await Sync.stop();
    Sync.db = null;
    Sync.hasConflictBackup.value = false;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  /// Device A pushes batch 24, edits batch 25 offline, then device B's
  /// batch 30 arrives as a newer rev: the pull stashes A's 25 as backup.
  Future<void> conflict() async {
    await Sync.init('u1');
    await settings().put('batch', 24);
    await Sync.push();
    await settings().put('batch', 25);
    await Future<void>.delayed(Duration.zero);
    await Sync.stop(); // keep the debounce from pushing 25
    final d = (await db.doc('users/u1').get()).data()!;
    await db.doc('users/u1').update({
      'rev': (d['rev'] as int) + 1,
      'data': (d['data'] as String).replaceFirst('24', '30'),
    });
    await Sync.pull(full: true);
    expect(settings().get('batch'), 30);
    expect(meta().get('backup'), contains('25'));
    expect(Sync.hasConflictBackup.value, isTrue);
  }

  group('restoreConflictBackup swaps', () {
    test('restores A, keeps B as the new backup, pushes A', () async {
      await conflict();
      expect(await Sync.restoreConflictBackup(), isTrue);
      expect(settings().get('batch'), 25);
      expect(meta().get('backup'), contains('30'));
      expect(meta().get('backup'), isNot(contains('25')));
      expect(Sync.hasConflictBackup.value, isTrue);
      final d = (await db.doc('users/u1').get()).data()!;
      expect(d['data'], contains('25'));
    });

    test('a second restore undoes the first', () async {
      await conflict();
      expect(await Sync.restoreConflictBackup(), isTrue);
      expect(await Sync.restoreConflictBackup(), isTrue);
      expect(settings().get('batch'), 30);
      expect(meta().get('backup'), contains('25'));
      expect(Sync.hasConflictBackup.value, isTrue);
      final d = (await db.doc('users/u1').get()).data()!;
      expect(d['data'], contains('30'));
    });

    test('a backup equal to the current data is dropped', () async {
      await settings().put('batch', 24);
      await meta().put('backup', Sync.snapshot());
      Sync.hasConflictBackup.value = true;
      expect(await Sync.restoreConflictBackup(), isTrue);
      expect(meta().containsKey('backup'), isFalse);
      expect(Sync.hasConflictBackup.value, isFalse);
    });

    test('a corrupt backup leaves data and backup untouched', () async {
      await conflict();
      final before = Sync.snapshot();
      const bad = '{"settingsBox": 7}';
      await meta().put('backup', bad);
      expect(await Sync.restoreConflictBackup(), isFalse);
      expect(Sync.snapshot(), before);
      expect(settings().get('batch'), 30);
      expect(meta().get('backup'), bad);
      expect(Sync.hasConflictBackup.value, isTrue);
    });
  });

  group('NoticeHost Restore mine', () {
    final nav = GlobalKey<NavigatorState>();
    Widget host() => MaterialApp(
      theme: AppPalette.light.materialTheme,
      navigatorKey: nav,
      builder:
          (_, child) =>
              NoticeHost(enabled: false, navigatorKey: nav, child: child!),
      home: const Scaffold(body: Text('Home')),
    );

    Future<void> tapRestoreMine(WidgetTester t) async {
      await t.pumpWidget(host());
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      await t.tap(find.text('Restore mine'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
    }

    testWidgets('says what a restore changes first; Cancel changes nothing', (
      t,
    ) async {
      late String before;
      await t.runAsync(() async {
        await settings().put('batch', 24);
        await meta().put('backup', Sync.snapshot());
        await settings().put('batch', 25);
        before = Sync.snapshot();
      });
      Sync.hasConflictBackup.value = true;
      await tapRestoreMine(t);
      expect(find.text('Restore your offline edits?'), findsOneWidget);
      expect(find.text('Changes 1 setting'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      expect(Sync.snapshot(), before);
      expect(meta().containsKey('backup'), isTrue);
      expect(Sync.hasConflictBackup.value, isTrue);
    });

    test('the preview is what the restore then does', () async {
      await conflict();
      final preview = Sync.conflictPreview()!;
      expect(preview.lines, ['Changes 1 setting']);
      final before = Sync.snapshot();
      expect(await Sync.restoreConflictBackup(), isTrue);
      expect(diffSnapshots(before, Sync.snapshot()).lines, preview.lines);
      await Sync.dismissConflictBackup();
      expect(Sync.conflictPreview(), isNull);
    });

    testWidgets('a failed restore shows an error bar', (t) async {
      // Hive writes stall under fake time: seed in real time.
      await t.runAsync(() => meta().put('backup', '{"x": 1}'));
      Sync.hasConflictBackup.value = true;
      await t.pumpWidget(host());
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      await t.tap(find.text('Restore mine'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      expect(
        find.text(
          'Could not restore your backup. Your current data is unchanged.',
        ),
        findsOneWidget,
      );
      expect(meta().get('backup'), '{"x": 1}');
    });
  });
}

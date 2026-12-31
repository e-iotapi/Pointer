// The screen shown when saved data stops the app from starting
// (lib/app/startup_recovery.dart).
import 'dart:io';

import 'package:cgpa_calculator/app/startup_recovery.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/sync/sync_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Steps extends RecoverySteps {
  _Steps({this.isUnsaved = false, this.fail = false});
  final bool isUnsaved, fail;
  final calls = <String>[];

  @override
  Future<void> resetSettings() async {
    calls.add('reset');
    if (fail) throw StateError('no box');
  }

  @override
  Future<bool> unsaved() async => isUnsaved;

  @override
  Future<void> signOut() async => calls.add('sign out');

  @override
  void reload() => calls.add('reload');
}

void main() {
  testWidgets('Reset settings resets, then starts again', (t) async {
    final s = _Steps();
    await t.pumpWidget(StartupRecoveryApp(steps: s));
    expect(
      find.textContaining('keeps your courses, grades and marks'),
      findsOneWidget,
    );
    await t.tap(find.text('Reset settings'));
    await t.pumpAndSettle();
    expect(s.calls, ['reset', 'reload']);
  });

  testWidgets('a reset that fails says so and stays', (t) async {
    final s = _Steps(fail: true);
    await t.pumpWidget(StartupRecoveryApp(steps: s));
    await t.tap(find.text('Reset settings'));
    await t.pumpAndSettle();
    expect(s.calls, ['reset']);
    expect(find.text('That did not work. Try again.'), findsOneWidget);
  });

  testWidgets('signing out with unsaved edits asks first', (t) async {
    final s = _Steps(isUnsaved: true);
    await t.pumpWidget(StartupRecoveryApp(steps: s));
    await t.tap(find.text('Sign out & clear local cache'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('not saved to your account yet'),
      findsOneWidget,
    );
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(s.calls, isEmpty);
    await t.tap(find.text('Sign out & clear local cache'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(s.calls, ['sign out']);
  });

  testWidgets('with everything saved it signs out at once', (t) async {
    final s = _Steps();
    await t.pumpWidget(StartupRecoveryApp(steps: s));
    await t.tap(find.text('Sign out & clear local cache'));
    await t.pumpAndSettle();
    expect(s.calls, ['sign out']);
  });

  testWidgets('fits a small phone with large text', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(StartupRecoveryApp(steps: _Steps()));
    expect(t.takeException(), isNull);
  });

  group('on real boxes', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('recovery');
      Hive.init(dir.path);
    });
    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test(
      'a reset forgets the settings and nothing else in their box',
      () async {
        final box = await Hive.openBox('settingsBox');
        const kept = {
          'overrides': {
            'CS F111': {'_seen': 5},
          },
          'minor': 'Finance',
          'pinned_categories': ['DEL'],
          'course_order': {
            '1 - 1': ['CS F111'],
          },
          'pref.starred': ['CS F111'],
          'exam_facts': {'CS F111': 1},
        };
        await box.putAll({
          ...kept,
          for (final k in AppSettings.savedKeys) k: {'bad': 1},
        });
        await AppSettings.resetSaved();
        expect(box.toMap(), kept);
        expect(AppSettings.attach(box).theme, 'White');
      },
    );

    test('savedKeys is every key attach reads', () {
      final src =
          File('lib/core/settings/app_settings.dart').readAsStringSync();
      final attach = src.substring(
        src.indexOf('static AppSettings attach('),
        src.indexOf('static T _as<T>'),
      );
      final read = {
        for (final m in RegExp(
          r"_as(?:<[^>]*>)?\(\s*box,\s*'([^'$]+)'",
        ).allMatches(attach))
          m[1]!,
        for (final m in RegExp(r"box\.get\('([^']+)'\)").allMatches(attach))
          m[1]!,
        for (final i in [3, 4, 5]) 'profile${i}n',
      };
      expect(AppSettings.savedKeys.toSet(), read);
      expect(AppSettings.savedKeys, hasLength(read.length));
    });

    test(
      'unsaved edits are seen before sync starts, and when they cannot be read',
      () async {
        final meta = await Hive.openBox('syncMeta');
        await meta.put('last', 'A');
        expect(hasUnsyncedCopy(() => 'A'), isFalse);
        expect(hasUnsyncedCopy(() => 'B'), isTrue);
        expect(hasUnsyncedCopy(() => throw StateError('bad box')), isTrue);
      },
    );
  });
}

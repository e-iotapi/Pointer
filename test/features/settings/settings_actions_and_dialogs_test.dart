// Characterization tests for the dialogs and actions split out of
// settings_page.dart: same copy, limits, results and sign-out order.
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/features/settings/settings_actions.dart';
import 'package:cgpa_calculator/features/settings/settings_dialogs.dart';
import 'package:cgpa_calculator/features/settings/settings_page.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps a button that opens [open] and returns a getter for its result.
Future<T? Function()> opener<T>(
  WidgetTester t,
  Future<T?> Function(BuildContext) open,
) async {
  T? out;
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder:
            (c) => TextButton(
              onPressed: () async => out = await open(c),
              child: const Text('go'),
            ),
      ),
    ),
  );
  await t.tap(find.text('go'));
  await t.pumpAndSettle();
  return () => out;
}

Future<void> tapText(WidgetTester t, String text) async {
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

InkWell inkOf(WidgetTester t, String label) => t.widget<InkWell>(
  find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first,
);

class RecordingSteps extends SignOutSteps {
  RecordingSteps(this.log);
  final List<String> log;
  @override
  Future<void> syncFlush() async => log.add('syncFlush');
  @override
  Future<void> syncStop() async => log.add('syncStop');
  @override
  Future<void> telemetryFlush() async => log.add('telemetryFlush');
  @override
  void telemetryClear() => log.add('telemetryClear');
  @override
  Future<void> authSignOut() async => log.add('authSignOut');
  @override
  Future<void> clearLocal() async => log.add('clearLocal');
  @override
  void clearMirror() => log.add('clearMirror');
  @override
  Future<void> clearCaches() async => log.add('clearCaches');
  @override
  void resetScores() => log.add('resetScores');
  @override
  void reload() => log.add('reload');
}

void main() {
  setUp(() => AppSettings.instance = AppSettings());

  group('showRenameProfileDialog', () {
    testWidgets('prefills, caps at nine, returns the raw text', (t) async {
      final out = await opener(
        t,
        (c) => showRenameProfileDialog(c, index: 2, currentName: 'Expected'),
      );
      expect(find.text('Name profile 2'), findsOneWidget);
      expect(find.text('Nine letters at most'), findsOneWidget);
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.maxLength, 9);
      expect(field.controller!.text, 'Expected');
      await t.enterText(find.byType(TextField), '  Plan B ');
      await tapText(t, 'Save');
      expect(out(), '  Plan B ');
    });

    testWidgets('blank text comes back for the caller to fall back', (t) async {
      final out = await opener(
        t,
        (c) => showRenameProfileDialog(c, index: 1, currentName: 'Actual'),
      );
      await t.enterText(find.byType(TextField), '   ');
      await tapText(t, 'Save');
      expect(out(), '   ');
      expect(applyRenamedProfile(1, out()!).name, 'Profile 1');
    });

    testWidgets('Cancel returns null', (t) async {
      final out = await opener(
        t,
        (c) => showRenameProfileDialog(c, index: 1, currentName: 'Actual'),
      );
      await tapText(t, 'Cancel');
      expect(out(), isNull);
      expect(find.text('Name profile 1'), findsNothing);
    });
  });

  group('showImportOldSiteDialog', () {
    testWidgets('Import is disabled while empty or spaces', (t) async {
      final out = await opener(t, showImportOldSiteDialog);
      expect(find.text('Import from old site'), findsOneWidget);
      expect(inkOf(t, 'Import').onTap, isNull);
      await t.enterText(find.byType(TextField), '   ');
      await t.pump();
      expect(inkOf(t, 'Import').onTap, isNull);
      await tapText(t, 'Import');
      expect(find.text('Import from old site'), findsOneWidget);
      expect(out(), isNull);
    });

    testWidgets('filled: returns the pasted text', (t) async {
      final out = await opener(t, showImportOldSiteDialog);
      await t.enterText(find.byType(TextField), '{"a":1}');
      await t.pump();
      expect(inkOf(t, 'Import').onTap, isNotNull);
      await tapText(t, 'Import');
      expect(out(), '{"a":1}');
    });

    testWidgets('Cancel returns null', (t) async {
      final out = await opener(t, showImportOldSiteDialog);
      await t.enterText(find.byType(TextField), '{"a":1}');
      await tapText(t, 'Cancel');
      expect(out(), isNull);
    });
  });

  group('showReportProblemDialog', () {
    testWidgets('default type Bug, message trimmed', (t) async {
      final out = await opener(t, showReportProblemDialog);
      expect(find.text('Report a problem'), findsOneWidget);
      expect(
        find.text('Sent with your email so a reply is possible.'),
        findsOneWidget,
      );
      for (final l in ['Bug', 'Missing course', 'Suggestion']) {
        expect(find.text(l), findsOneWidget);
      }
      expect(t.widget<TextField>(find.byType(TextField)).maxLength, 2000);
      await t.enterText(find.byType(TextField), '  broken  ');
      await tapText(t, 'Send');
      expect(out(), (type: 'Bug', message: 'broken'));
    });

    testWidgets('picked type is sent', (t) async {
      final out = await opener(t, showReportProblemDialog);
      await tapText(t, 'Missing course');
      await t.enterText(find.byType(TextField), 'CS F111');
      await tapText(t, 'Send');
      expect(out(), (type: 'Missing course', message: 'CS F111'));
    });

    testWidgets('Cancel returns null', (t) async {
      final out = await opener(t, showReportProblemDialog);
      await tapText(t, 'Suggestion');
      await t.enterText(find.byType(TextField), 'idea');
      await tapText(t, 'Cancel');
      expect(out(), isNull);
    });
  });

  group('runSignOut', () {
    const tail = [
      'syncStop',
      'telemetryFlush',
      'telemetryClear',
      'authSignOut',
      'clearLocal',
      'clearMirror',
      'clearCaches',
      'resetScores',
      'reload',
    ];

    test('flush: true flushes sync first', () async {
      final log = <String>[];
      await runSignOut(steps: RecordingSteps(log));
      expect(log, ['syncFlush', ...tail]);
    });

    test('flush: false skips the sync flush only', () async {
      final log = <String>[];
      await runSignOut(flush: false, steps: RecordingSteps(log));
      expect(log, tail);
    });
  });

  test('buildReportPayload has every field', () {
    AppSettings.instance
      ..discipline = 'B3A7'
      ..batch = 23;
    final p = buildReportPayload(
      uid: 'u1',
      email: null,
      type: 'Suggestion',
      message: 'hi',
    );
    expect(p.keys.toSet(), {
      'uid',
      'email',
      'type',
      'message',
      'discipline',
      'batch',
      'appVersion',
      'userAgent',
      'createdAt',
    });
    expect(p['uid'], 'u1');
    expect(p['email'], '');
    expect(p['type'], 'Suggestion');
    expect(p['message'], 'hi');
    expect(p['discipline'], 'B3A7');
    expect(p['batch'], 23);
    expect(p['appVersion'], '2.3.1+131');
    expect(p['userAgent'], 'vm');
    expect(p['createdAt'], isA<FieldValue>());
    expect(
      buildReportPayload(
        uid: 'u',
        email: 'a@b.c',
        type: 'Bug',
        message: 'm',
      )['email'],
      'a@b.c',
    );
  });

  group('mayLeave', () {
    Future<bool? Function()> ask(WidgetTester t, bool unsynced) =>
        opener(t, (c) => mayLeave(c, unsynced));

    testWidgets('synced: true, no dialog', (t) async {
      final out = await ask(t, false);
      expect(find.text('Sign out?'), findsNothing);
      expect(out(), isTrue);
    });

    testWidgets('unsynced: Cancel is false', (t) async {
      final out = await ask(t, true);
      expect(find.text('Sign out?'), findsOneWidget);
      await tapText(t, 'Cancel');
      expect(out(), isFalse);
    });

    testWidgets('unsynced: Sign out is true', (t) async {
      final out = await ask(t, true);
      await tapText(t, 'Sign out');
      expect(out(), isTrue);
    });
  });

  group('applyRenamedProfile', () {
    test('profile 1 and 2 set their own names', () {
      expect(applyRenamedProfile(1, 'Now'), (name: 'Now', wasBlank: false));
      expect(applyRenamedProfile(2, 'Later'), (name: 'Later', wasBlank: false));
      expect(AppSettings.instance.profile1, 'Now');
      expect(AppSettings.instance.profile2, 'Later');
    });

    test('profile 3+ goes into moreProfiles', () {
      applyRenamedProfile(3, 'Three');
      applyRenamedProfile(5, 'Five');
      expect(AppSettings.instance.moreProfiles, ['Three', 'Profile 4', 'Five']);
    });

    test('trims, and blank falls back to the default', () {
      expect(applyRenamedProfile(4, '  Mid  ').name, 'Mid');
      expect(applyRenamedProfile(2, '   '), (
        name: 'Profile 2',
        wasBlank: true,
      ));
      expect(AppSettings.instance.profile2, 'Profile 2');
    });
  });
}

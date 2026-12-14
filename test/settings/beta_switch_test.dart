// QA-25: the Early access section and the warn-once switch.
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/features/settings/channel_switch.dart';
import 'package:cgpa_calculator/features/settings/settings_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SettingsView _view({
  bool? onBeta,
  bool betaFailed = false,
  VoidCallback? onSwitch,
}) => SettingsView(
  name: 'Siddharth',
  email: 'a@b.c',
  discipline: 'B3A7',
  batch: 24,
  isDark: false,
  profiles: const ['Actual', 'Expected'],
  onClose: () {},
  onPickDiscipline: (_) {},
  onTheme: (_) {},
  onRenameProfile: (_) {},
  onExport: () {},
  onImportOld: () {},
  onReport: () {},
  onReset: () {},
  onSignOut: () {},
  campus: 'Goa',
  onBeta: onBeta,
  betaFailed: betaFailed,
  onSwitchChannel: onSwitch,
);

Future<void> _pump(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(390, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(theme: AppPalette.light.materialTheme, home: home),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('no early access section by default', (t) async {
    await _pump(t, _view());
    expect(find.text('EARLY ACCESS'), findsNothing);
  });

  testWidgets('stable shows the switch off and runs the callback once', (
    t,
  ) async {
    var n = 0;
    await _pump(t, _view(onBeta: false, onSwitch: () => n++));
    expect(find.text('Try the beta'), findsOneWidget);
    expect(find.text('Go back to stable'), findsNothing);
    await t.tap(find.text('Try the beta'));
    expect(n, 1);
  });

  testWidgets('beta shows You are on the beta and Go back to stable', (
    t,
  ) async {
    var n = 0;
    await _pump(t, _view(onBeta: true, onSwitch: () => n++));
    expect(find.text('You are on the beta'), findsOneWidget);
    await t.tap(find.text('Go back to stable'));
    expect(n, 1);
    // No strip: nothing outside Settings' own section names the beta.
    expect(find.textContaining('Back to stable'), findsNothing);
  });

  testWidgets('the section sits between Appearance and Grade profiles', (
    t,
  ) async {
    await _pump(t, _view(onBeta: false, onSwitch: () {}));
    double y(String s) => t.getTopLeft(find.text(s)).dy;
    expect(y('APPEARANCE'), lessThan(y('EARLY ACCESS')));
    expect(y('EARLY ACCESS'), lessThan(y('GRADE PROFILES')));
  });

  Future<void> host(
    WidgetTester t, {
    required bool toBeta,
    required List<String> log,
    bool saveFails = false,
    bool overridden = false,
  }) async {
    await _pump(
      t,
      Scaffold(
        body: Builder(
          builder:
              (c) => TextButton(
                onPressed:
                    () => askAndSwitch(
                      c,
                      toBeta: toBeta,
                      overridden: overridden,
                      save: (b) async {
                        log.add('save $b');
                        if (saveFails) throw StateError('offline');
                      },
                      reload: () => log.add('reload'),
                    ),
                child: const Text('go'),
              ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  testWidgets('askAndSwitch warns once on the way in', (t) async {
    final log = <String>[];
    await host(t, toBeta: true, log: log);
    expect(find.text('Switch to the beta?'), findsOneWidget);
    expect(find.textContaining('still being tested'), findsOneWidget);
    await t.tap(find.text('Stay on stable'));
    await t.pumpAndSettle();
    expect(log, isEmpty);

    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text('Switch to beta'));
    await t.pumpAndSettle();
    expect(log, ['save true', 'reload']);
  });

  testWidgets('askAndSwitch back to stable asks nothing', (t) async {
    final log = <String>[];
    await host(t, toBeta: false, log: log);
    expect(find.text('Switch to the beta?'), findsNothing);
    expect(log, ['save false', 'reload']);
  });

  testWidgets('a failed save still reloads', (t) async {
    final log = <String>[];
    await host(t, toBeta: false, log: log, saveFails: true);
    expect(log, ['save false', 'reload']);
  });

  testWidgets('a ?channel= load never saves the account choice', (t) async {
    final log = <String>[];
    await host(t, toBeta: false, log: log, overridden: true);
    expect(log, ['reload']);
  });

  testWidgets('opted in but fallen back: says so and offers the way out', (
    t,
  ) async {
    var n = 0;
    await _pump(t, _view(onBeta: true, betaFailed: true, onSwitch: () => n++));
    expect(find.textContaining('did not load'), findsOneWidget);
    await t.tap(find.text('Go back to stable'));
    expect(n, 1);
  });

  test('an opted-in account can opt out on a ?channel=stable load', () {
    expect(betaSwitchOn(AppChannel.stable, true), isTrue);
    expect(betaSwitchOn(AppChannel.stable, false), isFalse);
    expect(betaSwitchOn(null, true), isNull);
    expect(channelIsOneOff(overridden: true, optedIn: true), isFalse);
    expect(channelIsOneOff(overridden: true, optedIn: false), isTrue);
  });

  test('off the web there is no channel', () {
    expect(appChannel(), isNull);
  });
}

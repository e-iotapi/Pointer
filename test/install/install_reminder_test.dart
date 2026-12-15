import 'package:cgpa_calculator/core/platform/install_hint.dart';
import 'package:cgpa_calculator/shared/sheets/install_reminder.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const iphone =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1';
const ipadAsMac =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/17.4 Safari/605.1.15';
const pixel =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like '
    'Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
const windows =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like '
    'Gecko) Chrome/124.0.0.0 Safari/537.36';

InstallHint hint(
  String ua, {
  bool touch = false,
  bool standalone = false,
  bool ready = false,
}) => installHintFor(
  ua,
  touch: touch,
  standalone: standalone,
  promptReady: ready,
);

void main() {
  group('installHintFor', () {
    test('phones in a browser tab', () {
      expect(hint(iphone, touch: true), InstallHint.ios);
      expect(hint(ipadAsMac, touch: true), InstallHint.ios);
      expect(hint(pixel, touch: true), InstallHint.androidSteps);
      expect(hint(pixel, touch: true, ready: true), InstallHint.androidPrompt);
    });
    test('in-app browsers get the open-in-browser hint', () {
      const base = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) ';
      for (final t in [
        'Instagram 300.0',
        'WhatsApp/2.24',
        '[FBAN/FBIOS;FBAV/450]',
        '[FBAV/450]',
        'Snapchat/12.0',
        'LinkedInApp',
      ]) {
        expect(hint('$base$t', touch: true), InstallHint.inApp, reason: t);
      }
      const wv =
          'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Version/4.0 Chrome/124.0 Mobile Safari/537.36';
      expect(hint(wv, touch: true), InstallHint.inApp);
      expect(hint('Windows NT 10.0 Instagram', touch: true), InstallHint.none);
      expect(hint('$base Instagram', standalone: true), InstallHint.none);
    });
    test('installed never shows', () {
      expect(hint(iphone, standalone: true), InstallHint.none);
      expect(hint(pixel, standalone: true, ready: true), InstallHint.none);
    });
    test('laptops and desktops never show', () {
      expect(hint(windows), InstallHint.none);
      expect(hint(windows, touch: true), InstallHint.none);
      expect(hint(ipadAsMac), InstallHint.none); // a real Mac: no touch
    });
  });

  group('InstallReminder popup', () {
    var prompts = 0;
    var ready = false;
    var disposed = 0;
    void Function(bool)? fire;

    InstallEnv env(String ua, {bool standalone = false}) => InstallEnv(
      ua: ua,
      touch: true,
      standalone: standalone,
      promptReady: () => ready,
      prompt: () {
        prompts++;
        ready = false; // index.html consumes the event synchronously
        return true;
      },
      listen: (run) {
        fire = run;
        return () => disposed++;
      },
    );

    /// A stand-in for Home: [open] is what its 600 ms timer calls.
    Future<void> home(WidgetTester t, InstallEnv e, {Size? size}) async {
      InstallReminder.debugEnv = e;
      if (size != null) {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
      }
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: Builder(
            builder:
                (c) => Scaffold(
                  body: TextButton(
                    key: const ValueKey('open'),
                    onPressed: () => InstallReminder.maybeShow(c),
                    child: const Text('Home'),
                  ),
                ),
          ),
        ),
      );
    }

    Future<void> open(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('open')), warnIfMissed: false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    setUp(() {
      prompts = 0;
      disposed = 0;
      ready = false;
      fire = null;
      InstallReminder.shown = false;
    });
    tearDown(() {
      InstallReminder.debugEnv = null;
      InstallReminder.shown = false;
    });

    final popup = find.text('Add Pointer to your Home Screen');

    testWidgets('iPhone: a dialog with three steps, no Install button', (
      t,
    ) async {
      await home(t, env(iphone));
      await open(t);
      expect(popup, findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Tap Share'), findsOneWidget);
      expect(find.text('Tap Add'), findsOneWidget);
      expect(find.text('Install'), findsNothing);
    });

    testWidgets('iPad (a Mac with touch): the same popup, centred', (t) async {
      addTearDown(t.view.reset);
      await home(t, env(ipadAsMac), size: const Size(1640, 2360));
      await open(t);
      expect(popup, findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
    });

    testWidgets('hidden when installed or on a laptop', (t) async {
      await home(t, env(iphone, standalone: true));
      await open(t);
      expect(popup, findsNothing);
      await home(t, env(windows));
      await open(t);
      expect(popup, findsNothing);
    });

    testWidgets('Not now closes it; Home asking again does not reopen it', (
      t,
    ) async {
      await home(t, env(iphone));
      await open(t);
      await t.tap(find.text('Not now'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(popup, findsNothing);
      await open(t);
      expect(popup, findsNothing);
      // A new open of the app starts clear.
      InstallReminder.shown = false;
      await open(t);
      expect(popup, findsOneWidget);
    });

    testWidgets('a tap outside closes it for the visit', (t) async {
      await home(t, env(iphone));
      await open(t);
      await t.tapAt(const Offset(5, 5));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(popup, findsNothing);
      await open(t);
      expect(popup, findsNothing);
    });

    testWidgets('never over another dialog', (t) async {
      await home(t, env(iphone));
      late BuildContext c;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (b) {
              c = b;
              return const Scaffold();
            },
          ),
        ),
      );
      InstallReminder.debugEnv = env(iphone);
      showDialog<void>(context: c, builder: (_) => const AlertDialog());
      await t.pump();
      await InstallReminder.maybeShow(c);
      await t.pump();
      expect(popup, findsNothing);
      expect(InstallReminder.shown, isFalse);
    });

    testWidgets('Android: Install calls the prompt, then the menu steps', (
      t,
    ) async {
      ready = true;
      await home(t, env(pixel));
      await open(t);
      await t.tap(find.text('Install'));
      await t.pump();
      expect(prompts, 1);
      expect(find.text('Install'), findsNothing);
      expect(find.text('Tap “Install app”'), findsOneWidget);
      expect(popup, findsOneWidget);
    });

    testWidgets('in-app browser: the open-in-browser line, no steps', (
      t,
    ) async {
      await home(t, env('$iphone Instagram 300'));
      await open(t);
      expect(find.textContaining('Open Pointer in Safari'), findsOneWidget);
      expect(find.text('Tap Share'), findsNothing);
      expect(find.text('Install'), findsNothing);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('closing the popup stops the listeners', (t) async {
      await home(t, env(iphone));
      await open(t);
      expect(disposed, 0);
      await t.tap(find.text('Not now'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(disposed, 1);
    });

    testWidgets('a prompt arriving late adds the button; install closes it', (
      t,
    ) async {
      await home(t, env(pixel));
      await open(t);
      expect(find.text('Install'), findsNothing);
      ready = true;
      fire!(false);
      await t.pump();
      expect(find.text('Install'), findsOneWidget);
      fire!(true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(popup, findsNothing);
    });
  });
}

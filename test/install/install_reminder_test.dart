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

  group('InstallReminder', () {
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
        return true;
      },
      listen: (run) {
        fire = run;
        return () => disposed++;
      },
    );

    Future<void> show(WidgetTester t, InstallEnv e) async {
      InstallReminder.debugEnv = e;
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: const Scaffold(body: InstallReminder()),
        ),
      );
    }

    setUp(() {
      prompts = 0;
      disposed = 0;
      ready = false;
      fire = null;
      InstallReminder.dismissed = false;
    });
    tearDown(() => InstallReminder.debugEnv = null);

    final card = find.textContaining('Add Pointer to your Home Screen');

    testWidgets('iPhone: three steps, no Install button', (t) async {
      await show(t, env(iphone));
      expect(card, findsOneWidget);
      expect(find.text('Tap Share'), findsOneWidget);
      expect(find.text('Tap “Add to Home Screen”'), findsOneWidget);
      expect(find.text('Tap Add'), findsOneWidget);
      expect(find.text('Install'), findsNothing);
    });

    testWidgets('hidden when installed', (t) async {
      await show(t, env(iphone, standalone: true));
      expect(card, findsNothing);
    });

    testWidgets('hidden on a laptop', (t) async {
      await show(t, env(windows));
      expect(card, findsNothing);
    });

    testWidgets('Not now hides it for the visit, and it returns next open', (
      t,
    ) async {
      await show(t, env(iphone));
      await t.tap(find.text('Not now'));
      await t.pump();
      expect(card, findsNothing);
      // The same visit, Home rebuilt: still hidden.
      await show(t, env(iphone));
      expect(card, findsNothing);
      // A new open starts with the flag clear.
      InstallReminder.dismissed = false;
      await t.pumpWidget(const SizedBox());
      await show(t, env(iphone));
      expect(card, findsOneWidget);
    });

    testWidgets('Android: Install button calls the prompt', (t) async {
      ready = true;
      await show(t, env(pixel));
      expect(find.text('Install'), findsOneWidget);
      await t.tap(find.text('Install'));
      expect(prompts, 1);
    });

    testWidgets('Install spends the prompt: the card shows the menu steps', (
      t,
    ) async {
      ready = true;
      InstallReminder.debugEnv = InstallEnv(
        ua: pixel,
        touch: true,
        standalone: false,
        promptReady: () => ready,
        prompt: () {
          prompts++;
          ready = false; // index.html consumes the event synchronously
          return true;
        },
        listen: (_) => () {},
      );
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: const Scaffold(body: InstallReminder()),
        ),
      );
      await t.tap(find.text('Install'));
      await t.pump();
      expect(find.text('Install'), findsNothing);
      expect(find.text('Tap “Install app”'), findsOneWidget);
    });

    testWidgets('in-app browser: short card, no steps, Not now', (t) async {
      await show(t, env('$iphone Instagram 300'));
      expect(find.textContaining('Open Pointer in Safari'), findsOneWidget);
      expect(find.text('Tap Share'), findsNothing);
      expect(find.text('Install'), findsNothing);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('disposing the card stops the listeners', (t) async {
      await show(t, env(iphone));
      expect(disposed, 0);
      await t.pumpWidget(const SizedBox());
      expect(disposed, 1);
    });

    testWidgets('Android with no prompt: menu steps', (t) async {
      await show(t, env(pixel));
      expect(find.text('Install'), findsNothing);
      expect(find.text('Tap “Install app”'), findsOneWidget);
    });

    testWidgets('a prompt arriving late adds the button; install hides it', (
      t,
    ) async {
      await show(t, env(pixel));
      ready = true;
      fire!(false);
      await t.pump();
      expect(find.text('Install'), findsOneWidget);
      fire!(true);
      await t.pump();
      expect(card, findsNothing);
    });
  });
}

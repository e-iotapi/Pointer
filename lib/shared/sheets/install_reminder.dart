import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/platform/install_hint.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:flutter/material.dart';

/// The browser facts the reminder reads; tests replace them.
class InstallEnv {
  const InstallEnv({
    required this.ua,
    required this.touch,
    required this.standalone,
    required this.promptReady,
    required this.prompt,
    required this.listen,
  });

  /// The real browser.
  InstallEnv.browser()
    : ua = userAgent(),
      touch = hasTouch(),
      standalone = isStandalone(),
      promptReady = installPromptReady,
      prompt = promptInstall,
      listen = onInstallEvent;

  final String ua;
  final bool touch;
  final bool standalone;
  final bool Function() promptReady;
  final bool Function() prompt;
  final void Function() Function(void Function(bool installed)) listen;
}

/// Shown on every open from a phone browser until Pointer is on the Home
/// Screen. "Not now" hides it for this visit only (memory, no storage).
/// 0 Firestore reads and writes.
class InstallReminder extends StatefulWidget {
  const InstallReminder({super.key});

  /// Tests set this; null reads the real browser.
  @visibleForTesting
  static InstallEnv? debugEnv;

  /// "Not now" was tapped since this page loaded.
  @visibleForTesting
  static bool dismissed = false;

  @override
  State<InstallReminder> createState() => _InstallReminderState();
}

class _InstallReminderState extends State<InstallReminder> {
  late final InstallEnv _env = InstallReminder.debugEnv ?? InstallEnv.browser();
  bool _installed = false;
  late final void Function() _stopListening;

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // A prompt that arrives after Home drew, or an install from it.
    _stopListening = _env.listen((installed) {
      if (!mounted) return;
      // The installed tab is still not standalone: hide it by hand.
      setState(() => _installed = _installed || installed);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (InstallReminder.dismissed || _installed) return const SizedBox.shrink();
    final hint = installHintFor(
      _env.ua,
      touch: _env.touch,
      standalone: _env.standalone,
      promptReady: _env.promptReady(),
    );
    if (hint == InstallHint.none) return const SizedBox.shrink();
    final p = AppPalette.of(context);
    final text = AppStyle.of(context).text;
    final inApp = hint == InstallHint.inApp;
    final steps = switch (hint) {
      InstallHint.ios => const [
        (Icons.ios_share, 'Tap Share'),
        (Icons.add_box_outlined, 'Tap “Add to Home Screen”'),
        (Icons.check_rounded, 'Tap Add'),
      ],
      InstallHint.androidSteps => const [
        (Icons.more_vert_rounded, 'Tap the browser menu'),
        (Icons.install_mobile_rounded, 'Tap “Install app”'),
      ],
      _ => const <(IconData, String)>[],
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: AppCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconTile(Icons.install_mobile_rounded),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    inApp
                        ? 'Open Pointer in Safari (iPhone) / Chrome (Android) '
                            'to add it to your Home Screen.'
                        : 'Add Pointer to your Home Screen. It opens faster '
                            'and works offline.',
                    style: text.body.copyWith(color: p.text),
                  ),
                ),
              ],
            ),
            for (final (icon, label) in steps) ...[
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(icon, size: 18, color: p.textMuted),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: text.caption.copyWith(color: p.text),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Space.sm),
            Row(
              children: [
                if (hint == InstallHint.androidPrompt)
                  PillButton(
                    label: 'Install',
                    icon: Icons.install_mobile_rounded,
                    selected: true,
                    height: Sizes.minTouch,
                    onPressed: () {
                      _env.prompt();
                      setState(() {});
                    },
                  ),
                const Spacer(),
                TextLink(
                  'Not now',
                  onTap: () => setState(() => InstallReminder.dismissed = true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

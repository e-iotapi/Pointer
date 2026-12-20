import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/platform/install_hint.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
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

/// The install popup: a modal dialog over Home, shortly after it first
/// appears, on every open from a phone or tablet browser until Pointer is on
/// the Home Screen. Once per visit (memory, no storage): "Not now", a tap
/// outside and Back all close it for this visit. 0 Firestore reads and writes.
class InstallReminder {
  /// Tests set this; null reads the real browser.
  @visibleForTesting
  static InstallEnv? debugEnv;

  /// The popup was shown since this page loaded.
  @visibleForTesting
  static bool shown = false;

  /// Shows the popup unless it was already shown this visit, nothing is to be
  /// said (installed, laptop), or [context] is not the current route (a dialog
  /// or the sign-in flow is on top).
  static Future<void> maybeShow(BuildContext context) async {
    // The tour is not a route: wait for it, and show on the next open.
    if (shown || tourActive || !context.mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final env = debugEnv ?? InstallEnv.browser();
    if (_hint(env) == InstallHint.none) return;
    shown = true;
    await showDialog<void>(
      context: context,
      builder: (_) => _InstallPopup(env),
    );
  }
}

InstallHint _hint(InstallEnv e) => installHintFor(
  e.ua,
  touch: e.touch,
  standalone: e.standalone,
  promptReady: e.promptReady(),
);

class _InstallPopup extends StatefulWidget {
  const _InstallPopup(this.env);
  final InstallEnv env;

  @override
  State<_InstallPopup> createState() => _InstallPopupState();
}

class _InstallPopupState extends State<_InstallPopup> {
  late final void Function() _stopListening;

  @override
  void initState() {
    super.initState();
    // A prompt that arrives after the popup drew, or an install from it.
    _stopListening = widget.env.listen((installed) {
      if (!mounted) return;
      if (installed) {
        Navigator.pop(context);
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hint = _hint(widget.env);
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
    return AppDialog(
      title: inApp ? 'Open in your browser' : 'Add Pointer to your Home Screen',
      body:
          inApp
              ? 'Open Pointer in Safari (iPhone) / Chrome (Android) '
                  'to add it to your Home Screen.'
              : 'It opens faster and works offline.',
      content:
          steps.isEmpty
              ? null
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Space.sm,
                children: [
                  for (final (icon, label) in steps)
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
              ),
      actions: [
        DialogAction('Not now', onTap: () => Navigator.pop(context)),
        if (hint == InstallHint.androidPrompt)
          DialogAction(
            'Install',
            ink: true,
            onTap: () {
              widget.env.prompt();
              setState(() {});
            },
          ),
      ],
    );
  }
}

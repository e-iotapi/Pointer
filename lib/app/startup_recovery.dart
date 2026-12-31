import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/sync/sync_storage.dart';
import 'package:cgpa_calculator/features/settings/settings_actions.dart';
import 'package:cgpa_calculator/features/settings/settings_page.dart'
    show mayLeave;
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// What the recovery screen does, in production form. Tests replace it.
class RecoverySteps {
  const RecoverySteps();

  /// Puts the settings screen's own values back to their defaults and sends
  /// them to the account, so it does not hand the bad value back. Courses,
  /// marks and everything else in the box stay. Offline, or before sync has
  /// started, the next start sends them.
  Future<void> resetSettings() async {
    await AppSettings.resetSaved();
    try {
      await Sync.push().timeout(const Duration(seconds: 5));
    } on Object catch (e) {
      debugPrint('recovery push: $e');
    }
  }

  /// Whether this device holds edits the account does not.
  Future<bool> unsaved() async {
    await Sync.flush();
    return hasUnsyncedCopy(Sync.snapshot);
  }

  Future<void> signOut() async {
    try {
      await runSignOut(flush: false);
    } on Object catch (e) {
      // The boxes themselves do not open: remove them.
      debugPrint('recovery sign-out: $e');
      await deleteSyncBoxes();
      await FirebaseAuth.instance.signOut();
      reload();
    }
  }

  void reload() => reloadPage();
}

/// Shown in place of the app when it cannot start (a saved value it cannot
/// read): reset the settings, or sign out and start clean.
class StartupRecoveryApp extends StatelessWidget {
  const StartupRecoveryApp({super.key, this.steps = const RecoverySteps()});

  final RecoverySteps steps;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pointer',
    debugShowCheckedModeBanner: false,
    theme: AppPalette.light.materialTheme,
    home: _Recovery(steps),
  );
}

class _Recovery extends StatefulWidget {
  const _Recovery(this.steps);
  final RecoverySteps steps;

  @override
  State<_Recovery> createState() => _RecoveryState();
}

class _RecoveryState extends State<_Recovery> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<bool> Function() step) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await step()) widget.steps.reload();
    } on Object catch (e) {
      debugPrint('recovery: $e');
      _error = 'That did not work. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _reset() async {
    await widget.steps.resetSettings();
    return true;
  }

  Future<bool> _signOut() async {
    final unsaved = await widget.steps.unsaved();
    if (!mounted || !await mayLeave(context, unsaved)) return false;
    await widget.steps.signOut(); // reloads by itself
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.gutter),
            child: AppDialog(
              title: 'Pointer could not start',
              body:
                  'A saved setting could not be read. Resetting your settings '
                  'keeps your courses, grades and marks. You will pick your '
                  'degree and campus again.',
              content:
                  _error == null
                      ? null
                      : Text(
                        _error!,
                        style: TypeScale.caption.copyWith(color: p.behind),
                      ),
              actions: [
                DialogAction(
                  'Reset settings',
                  onTap: _busy ? null : () => _run(_reset),
                  ink: true,
                ),
                DialogAction(
                  'Sign out & clear local cache',
                  onTap: _busy ? null : () => _run(_signOut),
                  danger: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

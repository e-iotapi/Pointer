import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';

/// QA-25: moves to the beta ([toBeta]) or back to stable. Going to the beta
/// warns once; going back asks nothing. [save] keeps the choice (browser flag
/// and account); a failed save (offline, rules not live) is ignored because
/// the browser flag is what the next load reads. Then the page reloads at
/// the same address and `web/index.html` loads the right build.
Future<void> askAndSwitch(
  BuildContext context, {
  required bool toBeta,
  required Future<void> Function(bool beta) save,
  void Function()? reload,
  bool overridden = false,
}) async {
  if (toBeta) {
    final ok = await confirmDialog(
      context,
      title: 'Switch to the beta?',
      body:
          'The beta has features that are still being tested. Some may break '
          'or change. Your grades and settings are the same on both, and '
          'nothing is lost. You can go back to stable any time from Settings.',
      action: 'Switch to beta',
      cancel: 'Stay on stable',
    );
    if (!ok) return;
  }
  // A ?channel= load (already stripped from the address) is a one-off: the
  // account choice is left alone and the reload just returns to it.
  if (!overridden) {
    try {
      await save(toBeta).timeout(const Duration(seconds: 3));
    } on Object {
      // Offline or timed out: the local choice stands.
    }
  }
  TelemetryFunnels.betaChannelToggled(enabled: toBeta);
  await telemetry.flush(); // the reload would drop the buffer
  (reload ?? reloadPage)();
}

/// Whether the switch shows on: running the beta, or opted in (so an opted-in
/// account can opt out even on a `?channel=stable` load). Null off /calculator/.
bool? betaSwitchOn(AppChannel? now, bool optedIn) =>
    now == null ? null : now == AppChannel.beta || optedIn;

/// A `?channel=` load is a one-off that leaves the account choice alone,
/// unless the account is opted in: then the switch is a real opt-out.
bool channelIsOneOff({required bool overridden, required bool optedIn}) =>
    overridden && !optedIn;

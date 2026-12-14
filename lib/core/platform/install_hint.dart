import 'package:cgpa_calculator/core/platform/browser.dart';

/// What the install reminder shows.
enum InstallHint {
  /// Installed, or on a laptop or desktop.
  none,

  /// iPhone or iPad Safari: three steps, no install API.
  ios,

  /// Android with the browser's prompt waiting: a one-tap Install button.
  androidPrompt,

  /// Android with no prompt (never fired, used, or a browser without one).
  androidSteps,
}

/// The reminder for a browser with user agent [ua]. A phone is a mobile UA,
/// or an iPad reporting itself as a Mac with a touch screen ([touch]).
/// Installed is [standalone] (`display-mode: standalone` or iOS
/// `navigator.standalone`).
InstallHint installHintFor(
  String ua, {
  required bool touch,
  required bool standalone,
  required bool promptReady,
}) {
  if (standalone) return InstallHint.none;
  return switch (parseInstallTarget(ua, touch: touch).device) {
    InstallDevice.ios => InstallHint.ios,
    InstallDevice.android =>
      promptReady ? InstallHint.androidPrompt : InstallHint.androidSteps,
    InstallDevice.desktop => InstallHint.none,
  };
}

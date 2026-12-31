import 'package:cgpa_calculator/core/platform/app_channel.dart';

void downloadBytes(List<int> bytes, String filename, String mime) {}

Future<String?> pickTextFile(String accept) async => null;

int stubReloads = 0;

void reloadPage() => stubReloads++;

String userAgent() => 'vm';

void sendBeacon(String url, String body) {}

void onUncaughtError(void Function(String text, String stack) run) {}

void markSignInRedirect() {}

bool takeSignInRedirect() => false;

bool isStandalone() => false;

/// Test hooks for what `web/index.html` sets in a browser.
AppChannel? stubChannel;
bool stubOverridden = false;
bool? stubMirror;

AppChannel? appChannel() => stubChannel;

bool channelOverridden() => stubOverridden;

bool? betaMirror() => stubMirror;

void setBetaMirror(bool beta) => stubMirror = beta;

void clearBetaMirror() => stubMirror = null;

void clearBetaTries() {}

bool hasTouch() => false;

int? hardwareConcurrency() => null;

double? deviceMemory() => null;

bool promptInstall() => false;

bool installPromptReady() => false;

void Function() onInstallEvent(void Function(bool installed) run) => () {};

Future<String?> pickPdfText() async => null;

Future<String> ttTool(String fn, List<String> args) =>
    throw UnsupportedError('The timetable reader runs in the browser only');

void Function() watchPdfDrop(
  void Function(Future<String?> Function() read) onDrop,
) => () {};

void onPageHidden(void Function() run) {}

Future<void> whenPageVisible() async {}

void openUrl(String url) {}

void forgetSavedSignIn() {}

void onDomPointerDown(void Function(double x, double y) run) {}

String? emulatorProject() => null;

void downloadBytes(List<int> bytes, String filename, String mime) {}

Future<String?> pickTextFile(String accept) async => null;

void reloadPage() {}

String userAgent() => 'vm';

void sendBeacon(String url, String body) {}

void markSignInRedirect() {}

bool takeSignInRedirect() => false;

bool isStandalone() => false;

bool hasTouch() => false;

int? hardwareConcurrency() => null;

double? deviceMemory() => null;

bool promptInstall() => false;

Future<String?> pickPdfText() async => null;

Future<String> ttTool(String fn, List<String> args) =>
    throw UnsupportedError('The timetable reader runs in the browser only');

void Function() watchPdfDrop(
  void Function(Future<String?> Function() read) onDrop,
) => () {};

void onPageHidden(void Function() run) {}

void openUrl(String url) {}

void forgetSavedSignIn() {}

void onDomPointerDown(void Function(double x, double y) run) {}

String? emulatorProject() => null;

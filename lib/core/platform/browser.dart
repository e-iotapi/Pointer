import 'package:cgpa_calculator/core/platform/app_channel.dart';
import 'package:cgpa_calculator/core/platform/browser_stub.dart'
    if (dart.library.js_interop) 'package:cgpa_calculator/core/platform/browser_web.dart'
    as impl;

export 'package:cgpa_calculator/core/platform/app_channel.dart';

/// Browser-only actions, kept here so the rest of lib/ compiles and tests on
/// the VM.

/// Triggers a download of [bytes] as [filename].
void downloadBytes(List<int> bytes, String filename, String mime) =>
    impl.downloadBytes(bytes, filename, mime);

/// Opens a file picker and returns the chosen file's text, or null if the
/// user cancelled.
Future<String?> pickTextFile(String accept) => impl.pickTextFile(accept);

/// Reloads the page.
void reloadPage() => impl.reloadPage();

/// Runs [run] when the page is hidden or closed (tab switch, app switch,
/// closing the tab): the last moment to flush pending writes.
void onPageHidden(void Function() run) => impl.onPageHidden(run);

/// Completes once the page is visible: at once if it is now, else when the
/// person comes back to it.
Future<void> whenPageVisible() => impl.whenPageVisible();

/// Runs [run] with every pointer-down's page position, seen by the page
/// before Flutter: with the semantics tree on, a tap on a button reaches
/// Flutter as a tap action with no position.
void onDomPointerDown(void Function(double x, double y) run) =>
    impl.onDomPointerDown(run);

/// Opens [url] in a new tab; mail, phone and SMS links in place, where the
/// browser hands them to the right app.
void openUrl(String url) => impl.openUrl(url);

/// The emulator project a parallel E2E worker set on
/// `window.pointerEmulatorProject` before the app loaded; null otherwise.
String? emulatorProject() => impl.emulatorProject();

/// Deletes Firebase Auth's saved sign-in on this origin.
void forgetSavedSignIn() => impl.forgetSavedSignIn();

/// The browser's user agent, for bug reports.
String userAgent() => impl.userAgent();

/// Posts [body] to [url] in the background, even as the page unloads.
void sendBeacon(String url, String body) => impl.sendBeacon(url, body);

/// Runs [run] with the text and stack of every error nothing caught.
void onUncaughtError(void Function(String text, String stack) run) =>
    impl.onUncaughtError(run);

/// Notes, for this tab, that sign-in left for Google by redirect.
void markSignInRedirect() => impl.markSignInRedirect();

/// Whether this load is the return from a sign-in redirect; clears the note.
bool takeSignInRedirect() => impl.takeSignInRedirect();

/// Running as the installed app rather than in a browser tab.
bool isStandalone() => impl.isStandalone();

/// The build in this tab, or null off `/calculator/` (staging, localhost,
/// tests): the loader in `web/index.html` sets it before Flutter starts.
AppChannel? appChannel() => impl.appChannel();

/// This load came with `?channel=beta` or `?channel=stable`, a one-off that
/// beats the saved choice.
bool channelOverridden() => impl.channelOverridden();

/// The saved beta choice the loader reads (localStorage), null when unset.
bool? betaMirror() => impl.betaMirror();

/// Sets [betaMirror]; takes effect on the next load.
void setBetaMirror(bool beta) => impl.setBetaMirror(beta);

/// Removes the saved beta choice (sign-out).
void clearBetaMirror() => impl.clearBetaMirror();

/// Clears this tab's count of failed beta loads (a fresh opt-in).
void clearBetaTries() => impl.clearBetaTries();

/// The kind of device that installs the app to its home screen.
enum InstallDevice { ios, android, desktop }

/// The browser the person installs from.
enum InstallBrowser { safari, chrome, edge, firefox, samsung, opera, other }

/// Which home-screen steps apply: the device, and the browser on it.
typedef InstallTarget = ({InstallDevice device, InstallBrowser browser});

/// The device and browser this page runs in.
InstallTarget installTarget() =>
    parseInstallTarget(impl.userAgent(), touch: impl.hasTouch());

/// Logical CPU cores, when the browser exposes it (docs/topics/05_ui_and_routing.md).
int? hardwareConcurrency() => impl.hardwareConcurrency();

/// Approximate device RAM in GB, Chrome only (docs/topics/05_ui_and_routing.md).
double? deviceMemory() => impl.deviceMemory();

/// Reads [ua]. [touch] tells an iPad, which reports itself as a Mac, from a
/// Mac.
InstallTarget parseInstallTarget(String ua, {bool touch = false}) {
  ua = ua.toLowerCase();
  bool has(String s) => ua.contains(s);
  if (has('iphone') ||
      has('ipad') ||
      has('ipod') ||
      (has('macintosh') && touch)) {
    // Every iOS browser is WebKit; the UA names the app on top.
    final browser =
        has('crios')
            ? InstallBrowser.chrome
            : has('edgios')
            ? InstallBrowser.edge
            : has('fxios')
            ? InstallBrowser.firefox
            : has('safari') && !has('gsa/')
            ? InstallBrowser.safari
            : InstallBrowser.other;
    return (device: InstallDevice.ios, browser: browser);
  }
  final device = has('android') ? InstallDevice.android : InstallDevice.desktop;
  final browser =
      has('samsungbrowser')
          ? InstallBrowser.samsung
          : has('edg')
          ? InstallBrowser.edge
          : has('firefox')
          ? InstallBrowser.firefox
          : has('opr/') || has('opera')
          ? InstallBrowser.opera
          : has('chrome') || has('chromium')
          ? InstallBrowser.chrome
          : has('safari')
          ? InstallBrowser.safari
          : InstallBrowser.other;
  return (device: device, browser: browser);
}

/// Opens the browser's own install prompt. False when it has none to offer
/// (Safari, Firefox, or a prompt already used or dismissed).
bool promptInstall() => impl.promptInstall();

/// Whether the browser has offered its install prompt and it is still
/// unused: Android Chrome's `beforeinstallprompt`, saved by web/index.html.
bool installPromptReady() => impl.installPromptReady();

/// Runs [run] when the install prompt arrives (false) or the app gets
/// installed (true). Returns a function that stops listening.
void Function() onInstallEvent(void Function(bool installed) run) =>
    impl.onInstallEvent(run);

/// The device has a touch screen.
bool hasTouch() => impl.hasTouch();

/// Opens a PDF picker and returns the chosen file's text with positions (see
/// window.pickPdfText in index.html), or null if nothing was picked. Throws
/// a String when the file cannot be read.
Future<String?> pickPdfText() => impl.pickPdfText();

/// Calls [fn] (`extract` or `semOf`) of the timetable PDF reader in web/tt/ with JSON strings;
/// returns its JSON string. Throws UnsupportedError off the web.
Future<String> ttTool(String fn, List<String> args) => impl.ttTool(fn, args);

/// Until the returned function is called, a file dropped anywhere on the
/// page goes to [onDrop] as a read that, once called, returns the file's
/// text the way [pickPdfText] does.
void Function() watchPdfDrop(
  void Function(Future<String?> Function() read) onDrop,
) => impl.watchPdfDrop(onDrop);

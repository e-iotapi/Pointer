import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:cgpa_calculator/core/platform/app_channel.dart';
import 'package:web/web.dart' as web;

void downloadBytes(List<int> bytes, String filename, String mime) {
  final blob = web.Blob(
    [Uint8List.fromList(bytes).toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = url;
  anchor.download = filename;
  anchor.style.display = 'none';
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}

Future<String?> pickTextFile(String accept) {
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.accept = accept;
  final done = Completer<String?>();

  input.onchange =
      ((web.Event _) {
        final files = input.files;
        if (files == null || files.length == 0) {
          if (!done.isCompleted) done.complete(null);
          return;
        }
        final reader = web.FileReader();
        reader.onload =
            ((web.Event _) {
              if (done.isCompleted) return;
              final r = reader.result;
              done.complete(r.isA<JSString>() ? (r as JSString).toDart : null);
            }).toJS;
        reader.onerror =
            ((web.Event _) {
              if (!done.isCompleted) {
                done.completeError('Could not read the file');
              }
            }).toJS;
        reader.readAsText(files.item(0)!);
      }).toJS;

  // Fires when the picker is dismissed without choosing anything.
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!done.isCompleted) done.complete(null);
    }).toJS,
  );

  input.click();
  return done.future;
}

void reloadPage() => web.window.location.reload();

String userAgent() => web.window.navigator.userAgent;

void sendBeacon(String url, String body) {
  web.window.navigator.sendBeacon(url, body.toJS);
}

void onUncaughtError(void Function(String text, String stack) run) {
  web.window.addEventListener(
    'error',
    ((web.Event e) {
      try {
        if (!e.isA<web.ErrorEvent>()) return;
        final error = (e as web.ErrorEvent).error;
        if (!error.isA<JSObject>()) return;
        final o = error as JSObject;
        final stack = o.getProperty<JSAny?>('stack'.toJS);
        // A Dart error is wrapped in a JS one whose text is its toString().
        run(
          o.callMethod<JSString>('toString'.toJS).toDart,
          stack.isA<JSString>() ? (stack as JSString).toDart : '',
        );
      } on Object {
        // Throwing here would come straight back as another error.
      }
    }).toJS,
  );
}

const _redirectKey = 'pointer.signInRedirect';

void markSignInRedirect() {
  try {
    web.window.sessionStorage.setItem(_redirectKey, '1');
  } on Object {
    // Storage blocked: the result still lands; only its error is unseen.
  }
}

bool takeSignInRedirect() {
  try {
    final s = web.window.sessionStorage;
    final was = s.getItem(_redirectKey) != null;
    s.removeItem(_redirectKey);
    return was;
  } on Object {
    return false;
  }
}

bool isStandalone() {
  // iOS has its own flag, and only iOS has it; trust it there over the media
  // query, which some WebKit builds answer for a Safari tab too.
  final ios =
      (web.window.navigator as JSObject)
          .getProperty<JSAny?>('standalone'.toJS)
          ?.dartify();
  if (ios is bool) return ios;
  return web.window.matchMedia('(display-mode: standalone)').matches;
}

bool hasTouch() => web.window.navigator.maxTouchPoints > 0;

/// Logical CPU cores, when the browser exposes it.
int? hardwareConcurrency() {
  final v =
      (web.window.navigator as JSObject)
          .getProperty<JSAny?>('hardwareConcurrency'.toJS)
          ?.dartify();
  // The WebAssembly build gets JS numbers back as doubles: `as int?` threw
  // there and blanked the app after its first frame.
  return v is num ? v.toInt() : null;
}

/// Approximate device RAM in GB (Chrome only; null elsewhere).
double? deviceMemory() {
  final v =
      (web.window.navigator as JSObject)
          .getProperty<JSAny?>('deviceMemory'.toJS)
          ?.dartify();
  return v is num ? v.toDouble() : null;
}

/// Calls window.promptInstall from index.html, which holds the deferred
/// beforeinstallprompt event.
bool promptInstall() {
  try {
    return globalContext.callMethod<JSAny?>('promptInstall'.toJS)?.dartify() ==
        true;
  } catch (_) {
    return false;
  }
}

bool installPromptReady() {
  try {
    return globalContext
            .callMethod<JSAny?>('canPromptInstall'.toJS)
            ?.dartify() ==
        true;
  } catch (_) {
    return false;
  }
}

void Function() onInstallEvent(void Function(bool installed) run) {
  final added = <(String, JSFunction)>[];
  for (final e in ['beforeinstallprompt', 'appinstalled']) {
    final f = ((web.Event _) => run(e == 'appinstalled')).toJS;
    web.window.addEventListener(e, f);
    added.add((e, f));
  }
  return () {
    for (final (e, f) in added) {
      web.window.removeEventListener(e, f);
    }
  };
}

/// Calls window.pickPdfText from index.html.
Future<String?> pickPdfText() async {
  final result =
      await globalContext
          .callMethod<JSPromise<JSString?>>('pickPdfText'.toJS)
          .toDart;
  return result?.toDart;
}

JSObject? _tt;

/// Imports web/tt/web_api.mjs once (window.pointerTtTool) and calls [fn] on it.
Future<String> ttTool(String fn, List<String> args) async {
  final m =
      _tt ??=
          await globalContext
              .callMethod<JSPromise<JSObject>>('pointerTtTool'.toJS)
              .toDart;
  return m
      .callMethodVarArgs<JSString>(fn.toJS, [for (final a in args) a.toJS])
      .toDart;
}

/// Calls window.watchPdfDrop from index.html.
void Function() watchPdfDrop(
  void Function(Future<String?> Function() read) onDrop,
) {
  final stop = globalContext.callMethod<JSFunction>(
    'watchPdfDrop'.toJS,
    ((JSFunction read) {
      onDrop(() async {
        final text =
            await (read.callAsFunction() as JSPromise<JSString?>).toDart;
        return text?.toDart;
      });
    }).toJS,
  );
  return () => stop.callAsFunction();
}

void onPageHidden(void Function() run) {
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (web.document.visibilityState == 'hidden') run();
    }).toJS,
  );
  web.window.addEventListener('pagehide', ((web.Event _) => run()).toJS);
}

Future<void> whenPageVisible() async {
  bool visible() => web.document.visibilityState != 'hidden';
  if (visible()) return;
  // By name: package:web's own provider picks the old webkit-prefixed event.
  await const web.EventStreamProvider<web.Event>('visibilitychange')
      .forTarget(web.document)
      .firstWhere((_) => visible());
}

void onDomPointerDown(void Function(double x, double y) run) {
  web.window.addEventListener(
    'pointerdown',
    ((web.PointerEvent e) => run(e.clientX.toDouble(), e.clientY.toDouble()))
        .toJS,
    web.AddEventListenerOptions(capture: true, passive: true),
  );
}

// IndexedDB runs requests in order, so Firebase's later open waits for this.
void forgetSavedSignIn() =>
    web.window.indexedDB.deleteDatabase('firebaseLocalStorageDb');

void openUrl(String url) {
  final app = RegExp(r'^(mailto|tel|sms):').hasMatch(url);
  web.window.open(
    url,
    app ? '_top' : '_blank',
    app ? '' : 'noopener,noreferrer',
  );
}

String? emulatorProject() =>
    (globalContext['pointerEmulatorProject'] as JSString?)?.toDart;

const _mirrorKey = 'pointer.betaOptIn';

AppChannel? appChannel() =>
    switch ((globalContext['__pointerChannel'] as JSString?)?.toDart) {
      'beta' => AppChannel.beta,
      'stable' => AppChannel.stable,
      _ => null,
    };

bool channelOverridden() =>
    (globalContext['__pointerOverride'] as JSBoolean?)?.toDart ?? false;

bool? betaMirror() {
  try {
    return switch (web.window.localStorage.getItem(_mirrorKey)) {
      '1' => true,
      '0' => false,
      _ => null,
    };
  } on Object {
    return null;
  }
}

void setBetaMirror(bool beta) {
  try {
    web.window.localStorage.setItem(_mirrorKey, beta ? '1' : '0');
  } on Object {
    // Storage blocked: the loader just never sees the choice.
  }
}

/// Forgets the saved beta choice (sign-out on a shared browser).
void clearBetaMirror() {
  try {
    web.window.localStorage.removeItem(_mirrorKey);
  } on Object {
    // Storage blocked: nothing was saved.
  }
}

/// Forgets this tab's failed-beta count, so a new opt-in gets two tries.
void clearBetaTries() {
  try {
    web.window.sessionStorage.removeItem('pointer.betaTries');
  } on Object {
    // Storage blocked: the loader counts nothing either.
  }
}

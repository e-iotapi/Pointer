/// Hears uncaught errors for two anonymous sinks: a count by class name
/// ([Telemetry]) and a report of what broke where ([ErrorLog]). Neither gets
/// the error's own text or anything personal.
library;

import 'package:cgpa_calculator/core/diag/error_log.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:flutter/foundation.dart';

final _typeRe = RegExp(r'^[A-Za-z0-9_]{1,40}$');

/// The error's class name without generic arguments (`_Map<String, int>` ->
/// `_Map`), or `Object` when that is not a plain identifier.
String safeErrorType(Object error) {
  final type = error.runtimeType.toString().split('<').first;
  return _typeRe.hasMatch(type) ? type : 'Object';
}

/// The class at the start of an error's text, or `Object` as above.
String _typeIn(String text) {
  final name = messageShape(text).split(': ').first;
  return _typeRe.hasMatch(name) ? name : 'Object';
}

bool _captured = false;

/// Chains [FlutterError.onError] and listens for errors nothing caught, to
/// count both as `error` events on [sink] and report them to [log]. Later
/// calls do nothing.
///
/// `PlatformDispatcher.onError` is not used: Flutter never calls it on the
/// web (flutter/flutter#100277), so [listen] hears the browser instead.
void captureAnonymousErrors({
  Telemetry? sink,
  ErrorLog? log,
  void Function(void Function(String text, String stack) run) listen =
      onUncaughtError,
}) {
  if (_captured) return;
  _captured = true;
  final out = sink ?? telemetry;
  final reports = log ?? errorLog;

  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    try {
      final e = details.exception;
      out.error('flutter_error', props: {'type': safeErrorType(e)});
      if (!details.silent) {
        final text = '$e';
        reports.report(
          'flutter_error',
          messageShape(text) == 'Unknown'
              ? "Instance of '${e.runtimeType}'"
              : text,
          '${details.stack ?? ''}',
        );
      }
    } on Object {
      // Counting must never hide the error itself.
    }
    if (previousFlutter != null) {
      previousFlutter(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  listen((text, stack) {
    // Browser extensions throw in the page too; ours come from `main.dart.js`.
    if (!stack.contains('.dart')) return;
    try {
      out.error('async_error', props: {'type': _typeIn(text)});
    } on Object {
      // As above.
    }
    reports.report('async_error', text, stack);
  });
}

/// Lets a test install the handlers again.
@visibleForTesting
void resetAnonymousErrorsForTest() => _captured = false;

/// Anonymous uncaught-error counter: only the error's class name is sent,
/// never its message, stack trace or anything personal.
library;

import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:flutter/foundation.dart';

final _typeRe = RegExp(r'^[A-Za-z0-9_]{1,40}$');

/// The error's class name without generic arguments (`_Map<String, int>` ->
/// `_Map`), or `Object` when that is not a plain identifier.
String safeErrorType(Object error) {
  final type = error.runtimeType.toString().split('<').first;
  return _typeRe.hasMatch(type) ? type : 'Object';
}

bool _captured = false;

/// Chains [FlutterError.onError] and [PlatformDispatcher.onError] to count
/// uncaught errors as `error` events on [sink]. Later calls do nothing.
void captureAnonymousErrors({Telemetry? sink}) {
  if (_captured) return;
  _captured = true;
  final out = sink ?? telemetry;

  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    try {
      out.error(
        'flutter_error',
        props: {'type': safeErrorType(details.exception)},
      );
    } on Object {
      // Counting must never hide the error itself.
    }
    if (previousFlutter != null) {
      previousFlutter(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  final previousAsync = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    try {
      out.error('async_error', props: {'type': safeErrorType(error)});
    } on Object {
      // As above.
    }
    return previousAsync?.call(error, stack) ?? false;
  };
}

/// Lets a test install the handlers again.
@visibleForTesting
void resetAnonymousErrorsForTest() => _captured = false;

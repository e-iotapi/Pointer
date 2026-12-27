import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

/// The one place uncaught errors are sent to PostHog (error tracking).
///
/// Dart's `Posthog().setup()` and its `errorTrackingConfig` are no-ops on web
/// (posthog-js is started from web/index.html), so the framework's two global
/// error hooks are wired here instead: [FlutterError.onError] for errors in
/// the widget framework and [PlatformDispatcher.onError] for uncaught async
/// errors. Each forwards to `Posthog().captureException`, then hands the error
/// on to whatever handler was installed before, so the app's behaviour
/// (console output, debug red screen) stays as it was.
///
/// Call once from main(), after WidgetsFlutterBinding.ensureInitialized().
void captureUncaughtErrors() {
  final previousFlutterOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    _send(details.exception, details.stack, 'flutter_error');
    if (previousFlutterOnError != null) {
      previousFlutterOnError(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  final previousDispatcherOnError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    _send(error, stack, 'platform_dispatcher');
    // Not handled here: keep the previous handler's answer, or let the
    // engine report it as it did before.
    return previousDispatcherOnError?.call(error, stack) ?? false;
  };
}

void _send(Object error, StackTrace? stack, String source) {
  // Sending analytics must never fail or stall the app.
  try {
    Posthog()
        .captureException(
          error: error,
          stackTrace: stack,
          properties: {'source': source, 'handled': false},
        )
        .catchError((Object _) {});
  } catch (_) {}
}

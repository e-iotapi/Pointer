/// Dedicated PostHog log channel. Only lines sent through [appLog] are
/// exported to PostHog Logs; the app's other output (`debugPrint`, `print`)
/// is untouched. Fire-and-forget: it never waits, throws or stalls the app.
/// Attributes must never carry an email, a name or any user-entered text.
library;

import 'package:posthog_flutter/posthog_flutter.dart';

/// Sends one structured log line to PostHog Logs.
void appLog(
  PostHogLogSeverity level,
  String body, [
  Map<String, Object>? attributes,
]) {
  try {
    Posthog()
        .captureLog(body: body, level: level, attributes: attributes)
        .catchError((Object _) {});
  } catch (_) {
    // Logging must never break the code path it describes.
  }
}

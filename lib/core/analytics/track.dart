/// Product analytics events (PostHog). Fire-and-forget: sending an event
/// never waits, throws or stalls the app's own work. The person is the one
/// identified at sign-in (`startApp`), so no id is passed here. Properties
/// never carry an email or a name.
library;

import 'package:posthog_flutter/posthog_flutter.dart';

/// Records [event] with [properties] for the signed-in person.
void track(String event, [Map<String, Object>? properties]) {
  try {
    Posthog()
        .capture(eventName: event, properties: properties)
        .catchError((Object _) {});
  } catch (_) {
    // Analytics must never break the action it describes.
  }
}

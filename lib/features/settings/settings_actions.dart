import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:cgpa_calculator/features/settings/settings_controller.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// The steps of sign-out, in production form. Tests subclass it to record
/// the order.
class SignOutSteps {
  const SignOutSteps();
  Future<void> syncFlush() => Sync.flush();
  Future<void> syncStop() => Sync.stop();
  Future<void> telemetryFlush() => telemetry.flush();
  void telemetryClear() => telemetry.clear();
  Future<void> authSignOut() => FirebaseAuth.instance.signOut();
  Future<void> clearLocal() => Sync.clearLocal();
  void clearMirror() => clearBetaMirror();
  Future<void> clearCaches() => clearAccountCaches();
  void resetScores() => ScreenScore.resetAll();
  void reload() => reloadPage();
}

/// Signs out, clears this device's copy and starts over.
Future<void> runSignOut({
  bool flush = true,
  SignOutSteps steps = const SignOutSteps(),
}) async {
  if (flush) await steps.syncFlush();
  await steps.syncStop();
  // Telemetry goes out while signed in, then nothing crosses accounts.
  await steps.telemetryFlush();
  steps.telemetryClear();
  await steps.authSignOut();
  await steps.clearLocal();
  steps.clearMirror();
  await steps.clearCaches();
  steps.resetScores();
  steps.reload();
}

/// The `reports` document Settings › Report a problem writes.
Map<String, Object> buildReportPayload({
  required String uid,
  String? email,
  required String type,
  required String message,
}) => {
  'uid': uid,
  'email': email ?? '',
  'type': type,
  'message': message,
  'discipline': AppSettings.instance.discipline,
  'batch': AppSettings.instance.batch,
  'appVersion': '2.3.1+131',
  'userAgent': userAgent(),
  'createdAt': FieldValue.serverTimestamp(),
};

/// Stores profile [index]'s new name (blank falls back to 'Profile $index').
/// Saving is the caller's.
({String name, bool wasBlank}) applyRenamedProfile(int index, String rawName) {
  final n = profileName(rawName, 'Profile $index');
  switch (index) {
    case 1:
      AppSettings.instance.profile1 = n;
    case 2:
      AppSettings.instance.profile2 = n;
    default:
      AppSettings.instance.moreProfiles[index - 3] = n;
  }
  return (name: n, wasBlank: rawName.trim().isEmpty);
}

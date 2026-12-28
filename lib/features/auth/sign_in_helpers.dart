import 'package:cgpa_calculator/auth_util.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Why [user] was turned away; [allowed] is what mayUseApp said.
/// [email] overrides `user.email` (tests pass it without a User).
String authRefusalMessage(
  User? user,
  bool? allowed, {
  String? email,
  required bool Function(String) isBits,
  String? Function(String?) removedCampus = removedCampusRefusal,
}) {
  final address = email ?? user?.email;
  final rejected = address ?? 'that account';
  if (allowed == false) {
    final removed = removedCampus(address);
    if (removed != null) return removed;
  }
  if (allowed == false && isBits(rejected)) {
    return "Pointer is for BITS students. Faculty and staff accounts can't "
        'use it.';
  }
  return allowed == null
      ? 'Could not check $rejected. Check your connection and try again.'
      : 'Sign in with your BITS email. $rejected is not a '
          'BITS Pilani campus account.';
}

/// The snack bar text for a failed Google sign-in.
String formatSignInError(Object error) =>
    error is String
        ? error
        : error is FirebaseAuthException && error.code == 'popup-closed-by-user'
        ? 'The sign-in window closed before it finished. Tap Sign in '
            'again: this time it opens Google in this tab.'
        : 'Sign-in failed: '
            '${error is FirebaseAuthException ? (error.message ?? error.code) : error}';

/// The routes whose guard sends a roleless deep link Home (BUG-51, BRK-010).
/// Matches the guarded routes, not "any path": prod serves the app at /calculator/.
bool isGuardedBootPath(String path) =>
    RegExp(r'/(maintain|admin|roles|campus)(/|$)').hasMatch(path);

/// Whether startApp waits for the live roles before the first frame.
bool shouldWaitForRolesBeforeApp({
  required String path,
  required bool privileged,
}) => isGuardedBootPath(path) && !privileged;

/// Whether [device] signs in by redirect rather than a popup.
bool deviceSignsInByRedirect(InstallDevice device) =>
    device != InstallDevice.desktop;

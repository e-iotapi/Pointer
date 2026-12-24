import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// What a student sees while Firestore's daily quota is spent (A5).
const busyMessage =
    'Pointer is busy right now. Your changes are saved on this device.';

/// Whether [e] is Firestore refusing for quota (`resource-exhausted`).
bool isQuotaExhausted(Object e) =>
    (e is FirebaseException && e.code == 'resource-exhausted') ||
    '$e'.contains('resource-exhausted');

/// Latches a cooldown after a `resource-exhausted`, so background sync,
/// prefetch and live re-reads pause instead of retrying (A5). Local data is
/// never touched: callers only skip their network work.
class QuotaGuard {
  QuotaGuard({this.cooldown = const Duration(minutes: 10), this.now});

  Duration cooldown;
  DateTime Function()? now;

  /// True while the cooldown runs.
  final busy = ValueNotifier<bool>(false);
  DateTime? _until;

  DateTime _now() => (now ?? DateTime.now)();

  /// Notes [e]; true (and the cooldown latched) when it is a quota refusal.
  bool note(Object e) {
    if (!isQuotaExhausted(e)) return false;
    _until = _now().add(cooldown);
    busy.value = true;
    return true;
  }

  /// Whether background reads and writes should wait.
  bool get paused {
    final u = _until;
    if (u != null && !_now().isBefore(u)) {
      _until = null;
      busy.value = false;
    }
    return _until != null;
  }

  /// Clears the latch, for tests.
  @visibleForTesting
  void reset() {
    _until = null;
    busy.value = false;
  }
}

/// The last campus head's calm switch (`Head.calm`, A6); false until one
/// says so. Set by `headFor`.
final calmMode = ValueNotifier<bool>(false);

/// The app's guard.
final quotaGuard = QuotaGuard();

/// Background work (prefetch, live re-reads) waits: quota cooldown or the
/// campus head's calm switch (A6).
bool get backgroundPaused => quotaGuard.paused || calmMode.value;

import 'package:cgpa_calculator/core/roles/claim_store.dart' show ClaimError;
import 'package:cgpa_calculator/core/load/quota_guard.dart';
import 'package:cgpa_calculator/core/roles/store_error.dart';
import 'package:flutter/foundation.dart';

/// A failed load or save, said plainly. Never includes the raw exception.
String problem(Object e) {
  if (e is ClaimError) return 'Another department already manages this course.';
  if (e is OfferingChanged) {
    return 'Updated by someone else. Reload before saving.';
  }
  if (quotaGuard.note(e)) return busyMessage;
  final s = '$e';
  if (s.contains('permission-denied')) {
    return 'Not allowed. Your access may have ended; sign in again or ask an '
        'owner.';
  }
  if (s.contains('unavailable') || s.contains('network')) {
    return 'No connection. Nothing was changed.';
  }
  if (s.contains('failed-precondition')) {
    return 'This list needs a database update an owner has to deploy. Try '
        'again later.';
  }
  debugPrint('$e');
  return "Couldn't load this. Try again.";
}

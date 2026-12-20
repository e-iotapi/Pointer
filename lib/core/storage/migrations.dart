import 'dart:convert';

import 'package:cgpa_calculator/core/roles/roles.dart' show campusOfAddress;
import 'package:cgpa_calculator/core/storage/course_link.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

/// Runs every local data migration, each idempotent. Returns how many
/// courses changed, so the caller can mark sync dirty. Same stored shapes
/// as before: no new keys, no new formats.
Future<int> runMigrations() async {
  var n = resetRemovedCampus(_signedInEmail());
  if (Hive.isBoxOpen(coursesBoxName)) {
    n += await mergeIdenticalDuplicateCourses();
  }
  return n;
}

String? _signedInEmail() {
  try {
    return FirebaseAuth.instance.currentUser?.email;
  } catch (_) {
    return null; // Firebase not started (tests)
  }
}

/// M2: Dubai is gone. A stored campus of `dubai` becomes the signed-in
/// address's campus, or `goa` for an owner address that names none. Returns
/// 1 when the synced `settingsBox` changed (the caller marks sync dirty);
/// the device-only view pick (`deviceBox`) is reset without counting.
int resetRemovedCampus(String? email) {
  final to = campusOfAddress(email ?? '') ?? 'goa';
  if (Hive.isBoxOpen('deviceBox') &&
      Hive.box('deviceBox').get('previewCampus') == 'dubai') {
    Hive.box('deviceBox').put('previewCampus', to);
  }
  if (!Hive.isBoxOpen('settingsBox') ||
      Hive.box('settingsBox').get('campus') != 'dubai') {
    return 0;
  }
  Hive.box('settingsBox').put('campus', to);
  return 1;
}

/// M1: courses added by search were once also written under their id, so the
/// same course sits twice in the box. Of each (id, sem) group whose copies
/// are all equal, keeps the key [saveCourse] would pick (the first) and
/// deletes the rest. Groups whose copies differ are left alone.
Future<int> mergeIdenticalDuplicateCourses() async {
  final box = Hive.box<Course>(coursesBoxName);
  final groups = <String, List<dynamic>>{};
  for (final k in box.keys) {
    final c = box.get(k);
    if (c != null) (groups['${c.id}\u0000${c.sem}'] ??= []).add(k);
  }
  var deleted = 0, differing = 0;
  for (final keys in groups.values) {
    if (keys.length < 2) continue;
    final first = jsonEncode(encodeCourse(box.get(keys.first)!));
    final same = keys.every(
      (k) => jsonEncode(encodeCourse(box.get(k)!)) == first,
    );
    if (!same) {
      differing++;
      continue;
    }
    await box.deleteAll(keys.skip(1));
    deleted += keys.length - 1;
  }
  if (differing > 0) {
    debugPrint('M1: $differing differing duplicate groups left as they are');
  }
  if (deleted > 0) await box.flush();
  return deleted;
}

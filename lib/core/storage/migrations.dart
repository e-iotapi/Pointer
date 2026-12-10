import 'dart:convert';

import 'package:cgpa_calculator/core/storage/course_link.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

/// Runs every local data migration, each idempotent. Returns how many
/// courses changed, so the caller can mark sync dirty. Same stored shapes
/// as before: no new keys, no new formats.
Future<int> runMigrations() async {
  if (!Hive.isBoxOpen(coursesBoxName)) return 0;
  return mergeIdenticalDuplicateCourses();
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

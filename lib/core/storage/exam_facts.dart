/// Writes the timetable's exam dates into the student's Midsem and Compre
/// (lib/core/grading/exam_facts.dart). Local Hive writes only.
library;

import 'package:cgpa_calculator/core/grading/exam_facts.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/offering.dart' show termOf;
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/overrides.dart';
import 'package:cgpa_calculator/core/timetable/auto_fill.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart' show OccKind;
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

const _key = 'examApplied';

/// The timetable last applied, for [reapplyExamFacts].
Timetable? _last;

/// [courseId]'s marker: `{mid|compre: date}` last written.
Map<String, String> examMarkerFor(String courseId) {
  if (!Hive.isBoxOpen('settingsBox')) return {};
  final all = Hive.box('settingsBox').get(_key);
  final m = all is Map ? all[courseId] : null;
  return {
    if (m is Map)
      for (final e in m.entries) '${e.key}': '${e.value}',
  };
}

Future<void> _setMarker(String courseId, Map<String, String> m) {
  final box = Hive.box('settingsBox');
  final raw = box.get(_key);
  return box.put(_key, {if (raw is Map) ...raw, courseId: m});
}

/// For each course the student takes in [t]'s term that [t] lists: its exam
/// dates into its Midsem and Compre. Run when the timetable marker moves.
Future<void> applyExamFacts(Timetable t) async {
  _last = t;
  if (!Hive.isBoxOpen(marksBoxName) ||
      !Hive.isBoxOpen('settingsBox') ||
      !Hive.isBoxOpen(coursesBoxName)) {
    return;
  }
  final term = termOfSem(t);
  if (term == null) return;
  try {
    for (final c in allCourses().toList()) {
      final taking = c.grade1 == GradeCode.ongoing || c.grade1 == GradeCode.clr;
      if (taking && termOf(AppSettings.instance.batch, c.sem) == term) {
        await reapplyExamFacts(c.id);
      }
    }
  } on Object catch (e) {
    debugPrint('[Pointer exam dates] $e');
  }
}

/// [courseId] against the timetable last applied; nothing before one is.
/// [restore]: kinds an offering just removed an untouched placeholder of.
Future<void> reapplyExamFacts(
  String courseId, {
  Set<OccKind> restore = const {},
}) async {
  final c = _last?.courses[courseId];
  if (c == null || !Hive.isBoxOpen(marksBoxName)) return;
  final marker = examMarkerFor(courseId);
  final p = planExamFacts(
    courseId: courseId,
    mine: evaluativesFor(courseId),
    tt: c,
    marker: marker,
    detached: detachedFor(courseId),
    restore: restore,
  );
  for (final e in p.save.entries) {
    await saveEvaluative(e.value, key: e.key);
  }
  final base = DateTime.now().microsecondsSinceEpoch;
  for (final (i, e) in p.add.indexed) {
    await saveEvaluative(e, key: 'eval:$courseId:${base + i}');
  }
  if (p.marker.toString() != marker.toString()) {
    await _setMarker(courseId, p.marker);
  }
}

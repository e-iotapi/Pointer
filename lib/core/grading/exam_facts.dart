/// A course's published exam dates reach its own Midsem and Compre
/// (docs/topics/02_data_sync_and_hive.md). Pure; core/storage/exam_facts.dart
/// writes the plan.
///
/// A marker per (course, kind) holds the date last written, so a part the
/// student changed is told apart from one still following the timetable, with
/// no `sourceId` on the component (the stable app would read an id it does
/// not know as a component that left the scheme).
library;

import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart' show OccKind;
import 'package:cgpa_calculator/core/timetable/timetable.dart';

/// Midsem or compre when [name] is exactly one ("Mid Semester", "Compre
/// exam"), else null.
OccKind? examKindExact(String name) => switch (examKeyOf(name)) {
  'mid' => OccKind.midsem,
  'compre' => OccKind.compre,
  _ => null,
};

/// The marker key of [k].
String examKey(OccKind k) => k == OccKind.midsem ? 'mid' : 'compre';

/// What [planExamFacts] changes.
class ExamPlan {
  /// Existing components, with the date set. Keys are marksBox keys.
  final save = <String, Evaluative>{};

  /// Components to add.
  final add = <Evaluative>[];

  /// The marker after the plan: the old one, then what changed.
  final marker = <String, String>{};
  bool get isEmpty => save.isEmpty && add.isEmpty;
}

/// Puts [tt]'s exam dates into the single part of [courseId]'s Midsem and
/// Compre components in [mine].
/// - No such component: one is added (weight 0, one unnamed part with the
///   date), unless a marker says it was added once and the student removed it;
///   [restore] kinds are added regardless (an offering removed an untouched
///   placeholder).
/// - The part is empty: filled, unless the student cleared it (an own
///   component with a marker) or made it theirs (a published one, [detached]).
/// - The part holds the marker date: moved to the new timetable date.
/// - Any other date is the student's or a role holder's: left.
/// A component with two or more parts is left alone.
ExamPlan planExamFacts({
  required String courseId,
  required List<(String, Evaluative)> mine,
  required TtCourse tt,
  required Map<String, String> marker,
  required Map<String, int> detached,
  Set<OccKind> restore = const {},
}) {
  final plan = ExamPlan()..marker.addAll(marker);
  for (final (kind, x) in [
    (OccKind.midsem, tt.mid),
    (OccKind.compre, tt.compre),
  ]) {
    if (x == null) continue;
    final k = examKey(kind), d = x.d, mk = marker[k];
    final comps = [
      for (final m in mine)
        if (examKindExact(m.$2.name) == kind) m,
    ];
    if (comps.isEmpty) {
      if (mk != null && !restore.contains(kind)) continue;
      plan.add.add(
        Evaluative(
          courseId: courseId,
          name: kind == OccKind.midsem ? 'Midsem' : 'Compre',
          weight: 0,
          parts: [EvalPart(name: '', outOf: 0, date: d)],
        ),
      );
      plan.marker[k] = d;
      continue;
    }
    final one = comps.where((m) => m.$2.parts.length == 1).firstOrNull;
    if (one == null) continue;
    final (key, e) = one;
    final cur = e.parts.single.date, id = e.sourceId;
    final empty = cur == null || cur.isEmpty;
    final official =
        id != null && !detached.keys.any((g) => ofComponent(g, id));
    final follow =
        cur != d && (empty ? (id != null ? official : mk == null) : cur == mk);
    if (cur == d || follow) plan.marker[k] = d;
    if (!follow) continue;
    plan.save[key] = Evaluative.fromJson(e.toJson())..parts.single.date = d;
  }
  return plan;
}

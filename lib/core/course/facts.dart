/// One course, one answer: title, credits, sections, each exam and the scheme,
/// from the sources that know them. Per fact the order is written once:
/// `the student's own ?? the offering (CR or president) ?? the timetable
/// broadcast`, the chain of official_scheme.dart.
library;

import 'package:cgpa_calculator/core/catalog/official.dart' show offeringFor;
import 'package:cgpa_calculator/core/grading/exam_facts.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/marks.dart' show evaluativesFor;
import 'package:cgpa_calculator/core/timetable/occurrences.dart' show OccKind;
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/course.dart';

/// Who a fact comes from.
enum FactSource { student, offering, timetable }

/// An exam's date (`YYYY-MM-DD`) and, when the timetable knows it for that
/// date, its minutes.
class ExamFact {
  const ExamFact(this.date, this.source, {this.start, this.end});
  final String date;
  final FactSource source;
  final int? start, end;
}

/// What is known of one course.
class CourseFacts {
  const CourseFacts({
    required this.title,
    required this.credits,
    required this.sections,
    required this.scheme,
    required Map<OccKind, ExamFact> exams,
  }) : _exams = exams;

  /// The catalogue row's title, else the timetable's.
  final String title;
  final double? credits;
  final List<TtSection> sections;

  /// The published scheme, or null.
  final Offering? scheme;
  final Map<OccKind, ExamFact> _exams;

  /// The exam of [kind], or null when nothing dates it.
  ExamFact? examOf(OccKind kind) => _exams[kind];
}

/// The facts of [row], [tt], [off] and the student's [mine], pure.
CourseFacts factsOf({
  Course? row,
  TtCourse? tt,
  Offering? off,
  Iterable<Evaluative> mine = const [],
}) {
  final exams = <OccKind, ExamFact>{};
  for (final (kind, x) in [
    (OccKind.midsem, tt?.mid),
    (OccKind.compre, tt?.compre),
  ]) {
    final own =
        [
          for (final e in mine)
            if (examKindExact(e.name) == kind && e.parts.length == 1) e,
        ].firstOrNull;
    final mineDate = own?.parts.single.date;
    final published =
        [
          for (final c in off?.components ?? const <OfferedComponent>[])
            if (examKindExact(c.name) == kind && c.parts.length == 1) c,
        ].firstOrNull?.parts.single.date;
    final date = (mineDate?.isNotEmpty ?? false) ? mineDate : published ?? x?.d;
    if (date == null) continue;
    final source =
        mineDate == date && date != published && date != x?.d
            ? FactSource.student
            : published == date
            ? FactSource.offering
            : FactSource.timetable;
    final timed = x != null && x.d == date;
    exams[kind] = ExamFact(
      date,
      source,
      start: timed ? x.s : null,
      end: timed ? x.e : null,
    );
  }
  return CourseFacts(
    title: row?.title ?? tt?.title ?? '',
    credits: row?.credits ?? tt?.credits?.toDouble(),
    sections: tt?.sections ?? const [],
    scheme: off,
    exams: exams,
  );
}

/// [courseId]'s facts from the catalogue row, the timetable [tt] and the
/// cached offering and marks on this device.
CourseFacts courseFacts(String courseId, {Timetable? tt}) {
  final row = allCourses().where((c) => c.id == courseId).firstOrNull;
  return factsOf(
    row: row,
    tt: tt?.courses[courseId],
    off: row == null ? null : offeringFor(row),
    mine: [for (final (_, e) in evaluativesFor(courseId)) e],
  );
}

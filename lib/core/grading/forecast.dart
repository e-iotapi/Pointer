import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/course.dart';

/// Forecasting on the Actual profile. Exact arithmetic on the same tally the
/// home screen uses (§2.1) — no fitted curves.

/// Courses still to earn: ungraded (CLR) or Ongoing, plus any NC with no
/// later passing or pending attempt under the same code — an NC has to be
/// repeated.
List<Course> outstandingCourses(Iterable<Course> all, String discipline) {
  final mine = all.where((c) => inDiscipline(c, discipline)).toList();
  final covered = {
    for (final c in mine)
      if (c.grade1 > 0 || creditsWithoutPoints(c.grade1) || _pending(c))
        normalizeCourseId(c.id),
  };
  return [
    for (final c in mine)
      if (_pending(c) ||
          (c.grade1 == GradeCode.nc &&
              !covered.contains(normalizeCourseId(c.id))))
        c,
  ];
}

/// Still to be graded: blank, or in progress.
bool _pending(Course c) =>
    c.grade1 == GradeCode.clr || c.grade1 == GradeCode.ongoing;

/// The credits [courses] would add if passed, counted by [tally].
double _credits(Iterable<Course> courses) =>
    tally(
      courses.map((c) => c.withGrade(Profile.actual.id, GradeCode.gd)),
      Profile.actual,
    ).shownCredits;

/// The credits of [outstandingCourses] for [discipline].
double remainingCredits(Iterable<Course> all, String discipline) =>
    _credits(outstandingCourses(all, discipline));

/// Semesters with ungraded courses, in [order], with their credits.
List<({String sem, double credits})> futureSemesters(
  Iterable<Course> all,
  String discipline,
  List<String> order,
) {
  final pending =
      all.where((c) => _pending(c) && inDiscipline(c, discipline)).toList();
  return [
    for (final s in order)
      if (pending.any((c) => c.sem == s))
        (sem: s, credits: _credits(pending.where((c) => c.sem == s))),
  ];
}

/// What the attempts that a retake in [sems] will replace count for now, on the
/// Actual profile. A retake overwrites the older attempt whatever it earns, so a
/// forecast takes these off before it adds the retake (owner, 2026-12-31).
GpaTally retakenTally(
  Iterable<Course> all,
  String discipline,
  Set<String> sems,
) {
  final mine = all.where((c) => inDiscipline(c, discipline)).toList();
  final again = {
    for (final c in mine)
      if (_pending(c) && c.id.isNotEmpty && sems.contains(c.sem))
        normalizeCourseId(c.id),
  };
  return tally(
    latestAttempts(
      mine,
      Profile.actual,
      semestersFor(discipline),
    ).where((c) => !_pending(c) && again.contains(normalizeCourseId(c.id))),
    Profile.actual,
  );
}

/// The average needed over [futureCredits] to finish at [target]:
/// (target × (done + future) − earned) / future. Null when nothing is left.
double? requiredAverage({
  required double target,
  required GpaTally done,
  required double futureCredits,
}) {
  if (futureCredits <= 0) return null;
  return (target * (done.gradedCredits + futureCredits) - done.points) /
      futureCredits;
}

/// [done] plus a planned SGPA over some credits. Take what the semester
/// retakes off [done] first ([retakenTally]).
GpaTally withPlanned(GpaTally done, double credits, double sgpa) {
  // An SGPA is not a grade code: tally the credits as A, then set the points.
  final term = tally([
    Course(
      title: '',
      id: '',
      sem: '',
      discipline: '',
      elective: '',
      credits: credits,
      grade1: gradeValues['A']!,
      grade2: GradeCode.clr,
    ),
  ], Profile.actual);
  return done +
      GpaTally(
        points: sgpa * term.gradedCredits,
        gradedCredits: term.gradedCredits,
        shownCredits: term.shownCredits,
      );
}

import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/course.dart';

/// The single implementation of SGPA and CGPA. Anything that shows a GPA or a
/// credit count calls this, or it will silently disagree with the home screen.
///
/// The rule, which is not the obvious sum/credits:
///  * points      = Σ grade × credits over courses with a letter grade (> 0)
///  * denominator = credits of letter-graded and GD courses, minus the GD
///    credits — i.e. GD passes but carries no weight
///  * shown       = every credit except those with a non-GD negative code
///                  (NC, CLR, RC, W…)
/// On a real transcript this is 1195 / 155 = 7.71 with 158 credits shown,
/// where 1195 / 158 would give 7.56.

/// Which grade column to read. Actual and Expected match the
/// `selectedprofile` global; the other three exist only in Compare.
enum Profile {
  actual(1),
  expected(2),
  third(3),
  fourth(4),
  fifth(5);

  const Profile(this.id);

  /// The grade column number.
  final int id;

  /// The profile with [id], or `null`.
  static Profile? fromId(int id) =>
      Profile.values.where((p) => p.id == id).firstOrNull;
}

/// The grade code of [c] under [profile].
int gradeOf(Course c, Profile profile) => c.gradeFor(profile.id);

/// A discipline code is two two-letter halves ("B3A7"); a course counts when
/// it belongs to either.
bool inDiscipline(Course c, String discipline) {
  // A damaged discipline shorter than 4 matches nothing missing (BRK-007).
  final d = discipline.padRight(4, '-');
  return c.discipline == d.substring(0, 2) || c.discipline == d.substring(2, 4);
}

/// Grade points and credits over some courses; add tallies with `+`.
class GpaTally {
  const GpaTally({
    required this.points,
    required this.gradedCredits,
    required this.shownCredits,
  });

  /// The tally of no courses.
  static const empty = GpaTally(points: 0, gradedCredits: 0, shownCredits: 0);

  /// The sum of grade times credits.
  final double points;

  /// The denominator.
  final double gradedCredits;

  /// The credit count the UI displays beside the GPA.
  final double shownCredits;

  /// Unrounded. 0 when nothing is graded.
  double get gpa => gradedCredits != 0 ? points / gradedCredits : 0;

  /// Rounded to two places, as a double, the way the home screen stores it.
  double get rounded =>
      gradedCredits != 0 ? double.parse(gpa.toStringAsFixed(2)) : 0;

  /// Two places as text, "0" when nothing is graded.
  String get fixed => gradedCredits != 0 ? gpa.toStringAsFixed(2) : '0';

  /// The combined tally of this and [o].
  GpaTally operator +(GpaTally o) => GpaTally(
    points: points + o.points,
    gradedCredits: gradedCredits + o.gradedCredits,
    shownCredits: shownCredits + o.shownCredits,
  );
}

/// Tallies [courses] under [profile], applying the GD and negative-code
/// rules above.
GpaTally tally(Iterable<Course> courses, Profile profile) {
  double s1 = 0, dontCount = 0, points = 0, shown = 0;
  for (final c in courses) {
    final g = gradeOf(c, profile);
    // A damaged credit value (NaN, infinite) counts as none (BRK-006).
    final credits = c.credits.isFinite ? c.credits : 0.0;
    // Kept in the original's shape — GD added then subtracted — so the
    // floating-point result is identical to what the app always showed.
    final noWeight = g == GradeCode.gd || creditGrades.contains(g);
    if (g > 0 || noWeight) s1 += credits;
    if (noWeight) dontCount += credits;
    if (g > 0) points += g * credits;
    if (!(g < 0 && !noWeight)) shown += credits;
  }
  return GpaTally(
    points: points,
    gradedCredits: s1 - dontCount,
    shownCredits: shown,
  );
}

/// Tallies the courses of semester [sem] that count for [discipline].
GpaTally semesterTally(
  Iterable<Course> courses, {
  required String sem,
  required String discipline,
  required Profile profile,
}) => tally(
  courses.where((c) => c.sem == sem && inDiscipline(c, discipline)),
  profile,
);

/// [courses] without the attempts a repeat replaced: for each course id, the
/// latest semester (by [order]) with a letter grade under [profile] is kept
/// and every attempt in an earlier semester is dropped. A course with no
/// letter grade keeps all its attempts; a sem not in [order] sorts first.
/// Courses with an empty id are never grouped.
List<Course> latestAttempts(
  Iterable<Course> courses,
  Profile profile,
  List<String> order,
) {
  final list = courses.toList();
  final rank = {for (var i = 0; i < order.length; i++) order[i]: i};
  int at(Course c) => rank[c.sem] ?? -1;
  final latest = <String, int>{};
  for (final c in list) {
    if (c.id.isEmpty || gradeOf(c, profile) <= 0) continue;
    final r = at(c);
    if (r > (latest[c.id] ?? -2)) latest[c.id] = r;
  }
  return [
    for (final c in list)
      if (at(c) >= (latest[c.id] ?? -1)) c,
  ];
}

/// Tallies every course that counts for [discipline], a repeated course
/// once, by its latest letter grade.
GpaTally cumulativeTally(
  Iterable<Course> courses, {
  required String discipline,
  required Profile profile,
}) => tally(
  latestAttempts(
    courses.where((c) => inDiscipline(c, discipline)),
    profile,
    semestersFor(discipline),
  ),
  profile,
);

/// CGPA as it stood after each semester in [semesters], which must be in
/// chronological order. Semesters with nothing graded are left out.
List<({String sem, GpaTally term, GpaTally running})> progression(
  Iterable<Course> courses, {
  required List<String> semesters,
  required String discipline,
  required Profile profile,
}) {
  final out = <({String sem, GpaTally term, GpaTally running})>[];
  var running = GpaTally.empty;
  final seen = <String>{};
  for (final sem in semesters) {
    final term = semesterTally(
      courses,
      sem: sem,
      discipline: discipline,
      profile: profile,
    );
    final prior = {...seen};
    seen.addAll([
      for (final c in courses)
        if (c.sem == sem && c.id.isNotEmpty && inDiscipline(c, discipline))
          c.id,
    ]);
    if (term.gradedCredits == 0) continue;
    // A repeat of an earlier semester's course: recount, so it counts once.
    final repeats = courses.any(
      (c) =>
          c.sem == sem &&
          c.id.isNotEmpty &&
          prior.contains(c.id) &&
          inDiscipline(c, discipline) &&
          gradeOf(c, profile) > 0,
    );
    if (repeats) {
      final upTo = semesters.sublist(0, semesters.indexOf(sem) + 1).toSet();
      running = tally(
        latestAttempts(
          courses.where(
            (c) => upTo.contains(c.sem) && inDiscipline(c, discipline),
          ),
          profile,
          semesters,
        ),
        profile,
      );
    } else {
      running += term;
    }
    out.add((sem: sem, term: term, running: running));
  }
  return out;
}

import 'package:cgpa_calculator/core/catalog/course_search.dart';
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/course.dart';

export 'package:cgpa_calculator/core/catalog/course_search.dart';

/// Credits one semester may carry without the administration's approval.
const maxSemesterCredits = 25.0;

/// Credits [held] already has in [sem].
double semesterCredits(Iterable<Course> held, String sem) =>
    held.where((c) => c.sem == sem).fold(0.0, (s, c) => s + c.credits);

/// "4 - 1" as shown: "4 − 1".
String semLabel(String sem) => sem.replaceAll('-', '−');

/// Human label for a tag, for [discipline].
String categoryLabel(String tag, String discipline) {
  final a = discipline.substring(0, 2), b = discipline.substring(2, 4);
  return switch (Elective.fromTag(tag)) {
    Elective.cdc1 => 'CDC ($a)',
    Elective.cdc2 => 'CDC ($b)',
    Elective.del1 => 'Disciplinary Elective ($a)',
    Elective.del2 => 'Disciplinary Elective ($b)',
    Elective.humanity => 'Humanity Elective',
    Elective.open => 'Open Elective',
    null => 'None',
  };
}

/// Tags offered in the "counts as" menu, as the legacy dropdown did.
List<String> categoryOptions(String discipline) {
  final a = discipline.substring(0, 2) != '--';
  final b = discipline.substring(2, 4) != '--';
  return [
    noCategory,
    if (a) Elective.cdc1.tag,
    if (b) Elective.cdc2.tag,
    Elective.open.tag,
    Elective.humanity.tag,
    // DEL1 is the first degree's (the M.Sc. half of a dual), DEL2 the second's.
    if (a) Elective.del1.tag,
    if (b) Elective.del2.tag,
  ];
}

/// The course as it will be stored.
Course newCourse(
  CourseHit hit, {
  required String sem,
  required String discipline,
  required String category,
  required Profile profile,
  required int grade,
}) => Course(
  title: hit.title,
  id: hit.id,
  credits: hit.credits,
  sem: sem,
  elective: category,
  discipline:
      discipline.substring(0, 2) != '--'
          ? discipline.substring(0, 2)
          : discipline.substring(2, 4),
  grade1: profile == Profile.actual ? grade : GradeCode.clr,
  grade2: profile == Profile.expected ? grade : GradeCode.clr,
);

/// SGPA of [sem] before and after adding [course]; null when nothing counts.
(double?, double?) sgpaChange(
  Iterable<Course> all,
  Course course, {
  required String sem,
  required String discipline,
  required Profile profile,
}) {
  double? g(Iterable<Course> cs) {
    final t = semesterTally(
      cs,
      sem: sem,
      discipline: discipline,
      profile: profile,
    );
    return t.gradedCredits == 0 ? null : t.rounded;
  }

  return (g(all), g([...all, course]));
}

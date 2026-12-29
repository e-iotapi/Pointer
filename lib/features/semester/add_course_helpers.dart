import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/course.dart';

/// A hand-typed course's id: "CS F111" from department and number.
String manualCourseId(String dept, String number) =>
    '${dept.trim().toUpperCase()} ${number.trim().toUpperCase()}';

/// " (grade A)" after a semester that already holds [c], or "" while it has
/// no grade in [profile].
String heldGradeNote(Course c, Profile profile) {
  final g = c.gradeFor(profile.id);
  return g == GradeCode.clr ? '' : ' (grade ${gradecalc(g)})';
}

import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/add_course_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

Course _c(int g1, int g2) => Course(
  title: 'Programming',
  id: 'CS F111',
  credits: 4,
  grade1: g1,
  grade2: g2,
  discipline: 'A7',
  sem: '1-1',
  elective: 'CDCN',
);

void main() {
  test('manualCourseId trims and upper-cases', () {
    expect(manualCourseId(' cs ', 'f111 '), 'CS F111');
    expect(manualCourseId('', ''), ' ');
  });

  test('heldGradeNote names the profile grade, blank when cleared', () {
    final a = reversegradecalc('A');
    final c = _c(a, GradeCode.clr);
    expect(heldGradeNote(c, Profile.actual), ' (grade ${gradecalc(a)})');
    expect(heldGradeNote(c, Profile.expected), '');
    expect(heldGradeNote(_c(GradeCode.clr, a), Profile.actual), '');
  });
}

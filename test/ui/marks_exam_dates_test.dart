@Tags(['ui_render'])
library;

import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/exam_facts.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/marks/add_evaluative_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';

/// A6: the Midsem of a course with no published scheme, before and after the
/// timetable's midsem and compre dates reach its Midsem and Compre.
void main() {
  const id = 'CS F111';
  late Course course;

  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    course = Course(
      title: 'Computer Programming',
      id: id,
      credits: 4,
      grade1: GradeCode.ongoing,
      grade2: GradeCode.ongoing,
      discipline: 'A7',
      sem: '4 - 1', // batch 23: 2026-27-1
      elective: '',
    );
    await Hive.box<Course>(coursesBoxName).add(course);
    await seedDefaultComponents(id, course.title);
  });

  Widget midsem() {
    final (k, e) = evaluativesFor(id).firstWhere((e) => e.$2.name == 'Midsem');
    return AddEvaluativePage(
      courseId: id,
      weighted: true,
      unassigned: 100,
      existing: e,
      existingKey: k,
    );
  }

  String iso(int days) => DateTime.now()
      .add(Duration(days: days))
      .toIso8601String()
      .substring(0, 10);

  testWidgets('s_marks_exam_before', (t) async {
    final errors = await renderScreen(
      t,
      's_marks_exam_before',
      () => midsem(),
      tall: 990,
    );
    expectRender('s_marks_exam_before', errors, const {});
  });

  testWidgets('s_marks_exam_dates', (t) async {
    await t.runAsync(
      () => applyExamFacts(
        Timetable(
          campus: 'goa',
          sem: '2026-27-1',
          publishedAt: 1,
          marker: 1,
          courses: {
            id: TtCourse(
              id: id,
              title: course.title,
              mid: TtExam(iso(10), 540, 630),
              compre: TtExam(iso(60), 540, 720),
            ),
          },
        ),
      ),
    );
    expect(
      evaluativesFor(
        id,
      ).firstWhere((e) => e.$2.name == 'Midsem').$2.parts.single.date,
      iso(10),
    );
    final errors = await renderScreen(
      t,
      's_marks_exam_dates',
      () => midsem(),
      tall: 990,
    );
    expectRender('s_marks_exam_dates', errors, const {});
  });
}

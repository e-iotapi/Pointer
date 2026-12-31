import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/widgets/course_row.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_scrubber.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fonts.dart';

Course _course(int g) => Course(
  title: 'Principles of Programming Languages',
  id: 'CS F301',
  credits: 3,
  grade1: g,
  grade2: GradeCode.clr,
  discipline: 'B3',
  sem: '4 - 1',
  elective: 'CDC',
);

Future<void> _pump(WidgetTester t, Size size, Widget child) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppPalette.light.materialTheme,
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  setUpAll(loadAppFonts);

  test('no short grade is longer than four letters, and no two are alike', () {
    final short = [for (final g in rareGrades) gradeShort(reversegradecalc(g))];
    expect(short.toSet(), hasLength(rareGrades.length));
    expect(short.every((s) => s.length <= 4), isTrue);
  });

  for (final size in const [Size(320, 640), Size(800, 600)]) {
    for (final label in ['Above Average', 'Unacceptable']) {
      testWidgets('wheel opened on $label does not overflow at ${size.width}', (
        t,
      ) async {
        await _pump(
          t,
          size,
          GradeScrubber(
            grade: reversegradecalc(label),
            onPicked: (_) {},
            child: const SizedBox(width: 34, height: 34),
          ),
        );
        final g = await t.startGesture(t.getCenter(find.byType(GradeScrubber)));
        await t.pump(const Duration(seconds: 1));
        expect(find.text(label), findsOneWidget);
        expect(t.takeException(), isNull);
        await g.up();
        await t.pump();
      });
    }

    // UI-10 (owner, 2026-12-31): short in the row at every width, in full for
    // a screen reader and on hover.
    for (final MapEntry(key: label, value: short)
        in const {
          'Outstanding': 'Out',
          'Excellent': 'Ex',
          'Very Good': 'VG',
          'Good': 'Good',
          'Above Average': 'AA',
          'Average': 'Avg',
          'Below Average': 'BA',
          'Fair': 'Fair',
          'Poor': 'Poor',
          'Acceptable': 'Acc',
          'Unacceptable': 'Unac',
          'Continuing': 'Cont',
          'ONG': 'ONG',
          'TGA': 'TGA',
        }.entries) {
      testWidgets('course row shows $label as $short at ${size.width}', (
        t,
      ) async {
        final h = t.ensureSemantics();
        final grade = reversegradecalc(label);
        await _pump(
          t,
          size,
          CourseRow(course: _course(grade), mode: SemesterMode.actual),
        );
        expect(
          find.descendant(
            of: find.byType(GradeChip),
            matching: find.text(short),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp('Grade ${gradeWords(grade)}')),
          findsOneWidget,
        );
        expect(find.byTooltip(gradeWords(grade)), findsOneWidget);
        expect(t.takeException(), isNull);
        h.dispose();
      });
    }
  }
}

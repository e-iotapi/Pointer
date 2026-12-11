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

    testWidgets('course row with Above Average at ${size.width}', (t) async {
      await _pump(
        t,
        size,
        CourseRow(
          course: _course(reversegradecalc('Above Average')),
          mode: SemesterMode.actual,
        ),
      );
      expect(find.byType(GradeChip), findsOneWidget);
      expect(find.text('Above Average'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}

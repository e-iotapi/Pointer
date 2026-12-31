// UI-11 and UI-12: a replaced attempt says so in its old semester, and every
// grade picker offers the same official grades.
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/widgets/course_fields.dart';
import 'package:cgpa_calculator/features/semester/widgets/course_row.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_menu.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fonts.dart';

Course _c(String id, int g, String sem, {int expected = GradeCode.clr}) =>
    Course(
      title: 'Principles of Programming Languages',
      id: id,
      credits: 3,
      grade1: g,
      grade2: expected,
      discipline: 'A7',
      sem: sem,
      elective: 'CDC',
    );

Set<Course> _replaced(List<Course> all, [Profile p = Profile.actual]) =>
    replacedAttempts(all, discipline: 'A7--', profile: p);

SemesterData _data(
  List<Course> all,
  String sem,
  SemesterMode mode, {
  (int, int) compared = (1, 2),
}) => SemesterData.from(
  allCourses: all,
  visible: [
    for (final c in all)
      if (c.sem == sem) c,
  ],
  sem: sem,
  semesters: const ['1 - 1', '1 - 2', '2 - 1', '2 - 2'],
  discipline: 'A7--',
  mode: mode,
  sort: CourseSort.values.first,
  profileNames: const ['Actual', 'Expected', 'P3', 'P4', 'P5'],
  compared: compared,
);

Future<void> _pump(
  WidgetTester t,
  Widget w, {
  Size size = const Size(320, 640),
  double text = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppPalette.light.materialTheme,
      home: Scaffold(
        body: MediaQuery.withClampedTextScaling(
          minScaleFactor: text,
          child: Center(child: SingleChildScrollView(child: w)),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(loadAppFonts);

  group('replacedAttempts', () {
    test('a later letter grade replaces the older one, lower or higher', () {
      for (final g in [10, 2]) {
        final old = _c('CS F111', 6, '1 - 1'),
            again = _c('CS F111', g, '2 - 1');
        expect(_replaced([old, again, _c('CS F211', 8, '1 - 1')]), {old});
      }
    });

    test('a later NC, W, RC, Ongoing or blank replaces nothing', () {
      for (final g in [
        GradeCode.nc,
        GradeCode.w,
        GradeCode.rc,
        GradeCode.ongoing,
        GradeCode.clr,
      ]) {
        expect(
          _replaced([_c('CS F111', 6, '1 - 1'), _c('CS F111', g, '2 - 1')]),
          isEmpty,
          reason: '$g',
        );
      }
    });

    test('three attempts: every one before the deciding one', () {
      final a = _c('CS F111', GradeCode.nc, '1 - 1'),
          b = _c('CS F111', 4, '1 - 2');
      final c = _c('CS F111', 8, '2 - 1'),
          d = _c('CS F111', GradeCode.nc, '2 - 2');
      expect(_replaced([d, c, b, a]), {a, b});
    });

    test(
      'each profile decides for itself, and the tally leaves the same ones out',
      () {
        final old = _c('CS F111', 6, '1 - 1', expected: 6);
        final again = _c('CS F111', GradeCode.clr, '2 - 1', expected: 9);
        expect(_replaced([old, again]), isEmpty);
        expect(_replaced([old, again], Profile.expected), {old});
        for (final p in [Profile.actual, Profile.expected]) {
          final all = [old, again];
          final left = [
            for (final c in all)
              if (!_replaced(all, p).contains(c)) c,
          ];
          expect(
            cumulativeTally(all, discipline: 'A7--', profile: p).gpa,
            tally(left, p).gpa,
          );
        }
      },
    );
  });

  group('the row of a replaced attempt', () {
    final old = _c('CS F111', 6, '1 - 1'), again = _c('CS F111', 9, '2 - 1');
    CourseRow row(SemesterData d) => CourseRow(
      course: d.courses.single,
      mode: d.mode,
      compared: d.compared,
      replacedIn: d.replacedIn(d.courses.single),
    );

    testWidgets('says Replaced and greys its grade; the active one does not', (
      t,
    ) async {
      final h = t.ensureSemantics();
      await _pump(t, row(_data([old, again], '1 - 1', SemesterMode.actual)));
      expect(find.text('Replaced'), findsOneWidget);
      expect(t.widget<GradeChip>(find.byType(GradeChip)).muted, isTrue);
      expect(
        find.bySemanticsLabel(RegExp('Grade C, replaced by a later attempt')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await _pump(t, row(_data([old, again], '2 - 1', SemesterMode.actual)));
      expect(find.text('Replaced'), findsNothing);
      expect(t.widget<GradeChip>(find.byType(GradeChip)).muted, isFalse);
      h.dispose();
    });

    testWidgets('a later NC leaves the older grade as it was', (t) async {
      final nc = _c('CS F111', GradeCode.nc, '2 - 1');
      await _pump(t, row(_data([old, nc], '1 - 1', SemesterMode.actual)));
      expect(find.text('Replaced'), findsNothing);
    });

    testWidgets('Compare greys only the profile it was replaced in', (t) async {
      await _pump(t, row(_data([old, again], '1 - 1', SemesterMode.compare)));
      final chips = t.widgetList<GradeChip>(find.byType(GradeChip)).toList();
      expect([for (final c in chips) c.grade], ['C', '–']);
      expect(chips.first.muted, isTrue);
      expect(t.takeException(), isNull);
    });
  });

  group('More grades', () {
    test(
      'rareGrades is every official grade the pickers do not show first',
      () {
        final shown = {
          ...letterGrades,
          for (final (g, _) in specialGrades) g,
          'ONG',
          'CLR',
        };
        expect(rareGrades, hasLength(19));
        expect({...rareGrades, ...shown}, gradeValues.keys.toSet());
        expect(rareGrades.toSet().intersection(shown), isEmpty);
      },
    );

    final pickers = <String, Widget Function(int, ValueChanged<int>)>{
      'the grade menu': (g, _) => GradeMenu(current: g),
      'the grade grid': (g, pick) => GradeGrid(value: g, onChanged: pick),
    };
    for (final MapEntry(key: name, value: build) in pickers.entries) {
      for (final text in [1.0, 1.5]) {
        testWidgets(
          '$name folds them, then shows all 19 at 320 wide, text x$text',
          (t) async {
            await _pump(t, build(8, (_) {}), text: text);
            for (final g in letterGrades) {
              expect(find.text(g.replaceAll('-', '−')), findsOneWidget);
            }
            expect(find.text('Outstanding'), findsNothing);
            await t.ensureVisible(find.text('More grades'));
            await t.tap(find.text('More grades'));
            await t.pumpAndSettle();
            for (final g in rareGrades) {
              expect(find.text(g), findsOneWidget, reason: g);
              // Wide enough to tap, one letter or many.
              final pill = find.ancestor(
                of: find.text(g),
                matching: find.byType(InkWell),
              );
              expect(
                t.getSize(pill.first).width,
                greaterThanOrEqualTo(44),
                reason: g,
              );
            }
            expect(t.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('a course that has one opens unfolded, and a tap picks', (
      t,
    ) async {
      final picked = <int>[];
      await _pump(t, GradeGrid(value: GradeCode.tga, onChanged: picked.add));
      await t.ensureVisible(find.text('Very Good'));
      await t.tap(find.text('Very Good'));
      expect(picked, [GradeCode.veryGood]);
    });
  });
}

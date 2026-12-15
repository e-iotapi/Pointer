// With FIGMA_OUT set, draws the Actual semester tab's states that
// semester_screenshots_test does not: empty, short viewport, pulled to clear.
// Stems: sem_actual__<state>_<mode>_<width>. Without FIGMA_OUT it does nothing.
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/semester_page.dart';
import 'package:cgpa_calculator/shared/layout/responsive.dart';
import 'package:cgpa_calculator/shared/widgets/app_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_data.dart';
import '../../helpers/figma_frames.dart';
import '../../helpers/fonts.dart';

Course _c(String t, String id, double cr, int g1, [int g2 = GradeCode.clr]) =>
    Course(
      title: t,
      id: id,
      credits: cr,
      grade1: g1,
      grade2: g2,
      discipline: 'B3',
      sem: '4 - 1',
      elective: 'CDC',
    );

final _courses = [
  _c('Principles of Programming Languages', 'CS F301', 2, 7, 8),
  _c('Theory of Computation', 'CS F351', 3, 8, 9),
  _c('Operating Systems', 'CS F372', 4, 10),
  _c('Technical Report Writing', 'BITS F112', 2, GradeCode.clr),
];

Widget _screen({required bool empty}) {
  final shown = empty ? <Course>[] : _courses;
  return ResponsiveScaffold(
    destinations: const [
      NavDestination(icon: Icons.home_outlined, label: 'Actual'),
      NavDestination(icon: Icons.bar_chart_rounded, label: 'Expected'),
      NavDestination(icon: Icons.open_in_full_rounded, label: 'Compare'),
      NavDestination(icon: Icons.workspace_premium_outlined, label: 'Offshoot'),
      NavDestination(icon: Icons.more_horiz_rounded, label: 'More'),
    ],
    selectedIndex: 0,
    onSelected: (_) {},
    body: SemesterView(
      data: SemesterData.from(
        allCourses: shown,
        visible: shown,
        sem: '4 - 1',
        semesters: semestersFor('B3A7'),
        discipline: 'B3A7',
        mode: SemesterMode.actual,
        sort: CourseSort.creditsAsc,
        profileNames: const ['Actual', 'Expected', 'P3', 'P4', 'P5'],
      ),
      greeting: 'Good evening',
      name: 'Siddharth',
      onSemesterSelected: (_) {},
      onSortSelected: (_) {},
      onExport: () {},
      onAddCourse: () {},
      onCompareChanged: (_, _) {},
      onCompareGradePicked: (_, _, _) {},
      onCourseTap: (_, _) {},
      onGradePicked: (_, _) {},
      onClearRequested: () {},
      onSwipe: (_) {},
      onOpenSettings: () {},
      onToggleTheme: () {},
    ),
  );
}

void main() {
  setUpAll(() async {
    if (figmaOut == null) return;
    await loadAppFonts();
    await seedAll();
  });

  testWidgets('sem_actual empty', (t) async {
    if (figmaOut == null) return;
    final e = await renderScreen(
      t,
      'sem_actual__empty',
      () => _screen(empty: true),
      open:
          (t) async =>
              expect(find.textContaining('No courses in'), findsWidgets),
    );
    expect(e, isEmpty);
  });

  // Phone height 560: under the 600 the strip needs to stay pinned.
  testWidgets('sem_actual short viewport', (t) async {
    if (figmaOut == null) return;
    final e = await renderScreen(
      t,
      'sem_actual__short',
      () => _screen(empty: false),
      tall: 560,
      frames: figmaFrames(560),
    );
    expect(e, isEmpty);
  });

  testWidgets('sem_actual pull to clear', (t) async {
    if (figmaOut == null) return;
    final e = await renderScreen(
      t,
      'sem_actual__pull',
      () => _screen(empty: false),
      open: (t) async {
        // Held, so the pull stays; a second passes so the clear timer is spent.
        final g = await t.startGesture(
          t.getCenter(find.byType(CustomScrollView)),
        );
        for (var i = 0; i < 10; i++) {
          await g.moveBy(const Offset(0, 40));
          await t.pump(const Duration(milliseconds: 16));
        }
        await t.pump(const Duration(milliseconds: 1100));
        expect(find.text('Hold to clear grades'), findsOneWidget);
      },
    );
    expect(e, isEmpty);
  });
}

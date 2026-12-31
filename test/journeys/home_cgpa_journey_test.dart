@Tags(['journey'])
library;

// Home: the four tabs, a grade change through the grade menu, a semester
// switch, adding a course, Stats and Import, and that all of it survives a
// reload. Every SGPA/CGPA on screen is checked against the tally functions
// (lib/core/grading/cgpa.dart) over what Hive holds.
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'harness.dart';

/// SGPA of [sem] and the CGPA as it stood after it, as Home must show them.
(String, String) figures(String sem, Profile p) {
  final all = Hive.box<Course>('coursesBox').values;
  final d = AppSettings.instance.discipline;
  final after =
      semestersFor(d).skipWhile((s) => s != sem).where((s) => s != sem).toSet();
  return (
    formatGpa(semesterTally(all, sem: sem, discipline: d, profile: p)),
    formatGpa(cumulativeTally(all, discipline: d, profile: p, leaveOut: after)),
  );
}

void main() {
  journeyTest('home: tabs, grade change, add course, persistence', (t) async {
    final h = await JourneyHarness.boot(t, flow: 'home-cgpa');
    h.expectRoute('/home');
    h.expectVisible('SGPA');
    final (sgpa0, cgpa0) = figures('1 - 1', Profile.actual);
    h.expectVisible(sgpa0);
    h.check(
      'CGPA shown is the tally',
      () => expect(find.text(cgpa0), findsWidgets),
    );

    await h.step('grade CHEM F111 B -> C through the grade menu', () async {
      await h.tap(find.bySemanticsLabel('Grade B'));
      h.expectVisible('CHANGE GRADE');
      await h.tap(
        find.descendant(of: find.byType(GradeMenu), matching: find.text('C')),
      );
    });
    h.check('Actual grade saved, Expected untouched', () {
      final c = h.course('CHEM F111')!;
      expect(c.grade1, reversegradecalc('C'));
      expect(c.grade2, 8);
    });
    final (sgpa1, cgpa1) = figures('1 - 1', Profile.actual);
    h.check('SGPA moved and matches the tally', () {
      expect(sgpa1, isNot(sgpa0));
      expect(find.text(sgpa1), findsWidgets);
      expect(find.text(cgpa1), findsWidgets);
    });

    // A pick redraws once its save lands, which a busy machine can make later
    // than one settle.
    Future<void> shown(String text) async {
      for (var i = 0; i < 100 && find.text(text).evaluate().isEmpty; i++) {
        await h.settle(1);
      }
    }

    await h.step('a rare grade, under More grades', () async {
      await h.tap(find.bySemanticsLabel('Grade C'));
      h.expectAbsent('Very Good');
      await h.tapText('More grades');
      await h.tapText('Very Good');
      await shown('VG');
    });
    h.check('it is saved, and short in the row', () {
      expect(h.course('CHEM F111')!.grade1, GradeCode.veryGood);
      expect(find.text('VG'), findsOneWidget);
    });
    await h.step('and back to C', () async {
      await h.tap(find.bySemanticsLabel('Grade Very Good'));
      await h.tap(
        find.descendant(of: find.byType(GradeMenu), matching: find.text('C')),
      );
      await shown(sgpa1);
    });
    h.check('the figures are as before', () {
      expect(figures('1 - 1', Profile.actual), (sgpa1, cgpa1));
      expect(find.text(sgpa1), findsWidgets);
    });

    await h.step('switch to semester 2 - 1', () => h.tapText('2 - 1'));
    h.check('semester saved and figures follow it', () {
      expect(Hive.box('settingsBox').get('currentsem'), '2 - 1');
      final (s, c) = figures('2 - 1', Profile.actual);
      expect(find.text(s), findsWidgets);
      expect(find.text(c), findsWidgets);
    });
    h.expectVisible('Data Structures and Algorithms');
    h.expectAbsent('General Chemistry');

    await h.step('Expected tab', () => h.tap(find.byTooltip('Expected')));
    h.expectRoute('/expected');
    h.check('Expected figures are the Expected tally', () {
      final (s, _) = figures('2 - 1', Profile.expected);
      expect(find.text(s), findsWidgets);
    });

    await h.step('Compare tab', () => h.tap(find.byTooltip('Compare')));
    h.expectRoute('/compare');
    h.expectVisible('ACTUAL');
    h.expectVisible('EXPECTED');

    await h.step('Offshoot tab', () => h.tap(find.byTooltip('Offshoot')));
    h.expectRoute('/offshoot');
    h.expectVisible('Finance offshoot');

    await h.step('back to Actual', () => h.tap(find.byTooltip('Actual')));
    h.expectRoute('/home');

    await h.step('open Stats', () => h.tap(find.bySemanticsLabel('Stats')));
    h.expectRoute('/stats');
    h.expectVisible('Progression');

    // ERP import is web-only; a link anywhere else goes back to the last tab.
    await h.step('Import outside the web', () => h.go('/import'));
    h.expectRoute('/home');

    await h.step('add a course to 2 - 1', () async {
      await h.tapText('Add');
      h.expectVisible('Add a course');
      await h.enterText(find.byType(EditableText).last, 'MATH F211');
      await h.tap(find.textContaining('Mathematics III').last);
    });
    await h.step('confirm the add', () => h.tapText('Add to 2 − 1'));
    h.expectAbsent('Add a course');
    h.check('MATH F211 stored in 2 - 1', () {
      expect(h.course('MATH F211', sem: '2 - 1'), isNotNull);
    });
    h.expectVisible('Mathematics III');

    await h.reload();
    h.expectRoute('/home');
    h.check('grade, semester and the new course survive the reload', () {
      expect(h.course('CHEM F111')!.grade1, reversegradecalc('C'));
      expect(h.course('MATH F211', sem: '2 - 1'), isNotNull);
      expect(AppSettings.instance.sem, '2 - 1');
      final (s, c) = figures('2 - 1', Profile.actual);
      expect(find.text(s), findsWidgets);
      expect(find.text(c), findsWidgets);
    });
    h.expectVisible('Mathematics III');
  });
}

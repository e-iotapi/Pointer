// With FIGMA_OUT set, draws the Stats states no other test exports: the Degree
// tab with no discipline or with unassigned courses, the Minor tab (with and
// without grades) and the planned-semesters block. Stems: s_stats__<state>_<mode>_<width>.
// Data goes into Hive before the screen is pumped (UI writes stall under fake time).
import 'package:cgpa_calculator/core/models/minors.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/minor.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/stats/stats_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../../helpers/fake_data.dart';
import '../../helpers/figma_frames.dart';
import '../../helpers/fonts.dart';

const _tall = 980.0;

Future<void> _tab(WidgetTester t, String label) async {
  await t.tap(find.text(label).first);
  await settle(t);
}

void main() {
  setUpAll(() async {
    if (figmaOut == null) return;
    await loadAppFonts();
    await seedAll();
  });

  Future<void> draw(
    WidgetTester t,
    String stem, {
    String discipline = 'B3A7',
    String? tab,
    String? expectText,
  }) async {
    final e = await renderScreen(
      t,
      stem,
      () => StatsPage(discipline: discipline),
      tall: _tall,
      open: (t) async {
        if (tab != null) await _tab(t, tab);
        if (expectText != null) {
          expect(find.textContaining(expectText), findsWidgets);
        }
      },
    );
    expect(e, isEmpty);
  }

  testWidgets('s_stats degree_no_discipline', (t) async {
    if (figmaOut == null) return;
    await draw(
      t,
      's_stats__degree_no_discipline',
      discipline: '----',
      tab: 'Degree',
      expectText: 'Choose your discipline',
    );
  });

  testWidgets('s_stats degree_unassigned', (t) async {
    if (figmaOut == null) return;
    final extra = Course(
      title: 'Special Topics',
      id: 'CS F999',
      credits: 3,
      grade1: 8,
      grade2: 8,
      discipline: 'A7',
      sem: '3 - 2',
      elective: 'CDC',
    );
    await t.runAsync(() => Hive.box<Course>(coursesBoxName).put('x', extra));
    addTearDown(() => Hive.box<Course>(coursesBoxName).delete('x'));
    await draw(
      t,
      's_stats__degree_unassigned',
      tab: 'Degree',
      expectText: 'Unassigned',
    );
  });

  testWidgets('s_stats minor', (t) async {
    if (figmaOut == null) return;
    await t.runAsync(() => setChosenMinor(minorNamed('Finance')));
    addTearDown(() => setChosenMinor(null));
    await draw(
      t,
      's_stats__minor',
      tab: 'Minor',
      expectText: 'Minor in Finance',
    );
  });

  testWidgets('s_stats minor_no_grades', (t) async {
    if (figmaOut == null) return;
    await t.runAsync(() => setChosenMinor(minorNamed('Data Science')));
    addTearDown(() => setChosenMinor(null));
    await draw(
      t,
      's_stats__minor_no_grades',
      tab: 'Minor',
      expectText: 'no grades yet',
    );
  });

  testWidgets('s_stats progress_planned', (t) async {
    if (figmaOut == null) return;
    await draw(t, 's_stats__planned');
  });
}

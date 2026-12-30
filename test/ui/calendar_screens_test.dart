// The Calendar's screens and sheets over a fake published timetable, for
// the board comparison:
//
//   SHOTS_DIR=/some/dir flutter test test/ui/calendar_screens_test.dart
@Tags(['ui_render'])
library;

import 'dart:async';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/usage/user_habits.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../helpers/fake_data.dart';
import '../helpers/fake_timetable.dart';
import '../helpers/fonts.dart';

// Wednesday 23 Sep 2026; its week is Mon 21 to Sun 27.
final _now = DateTime(2026, 9, 23, 10, 30);
const _aaa = 'AAA F111';

/// An earlier semester (2025-2) of one of the student's own courses, CS F351.
class _PastStore implements TimetableAdminStore {
  Timetable get _t {
    final j = fakeTimetable().toJson();
    final courses = j['courses'] as Map;
    courses['CS F351'] = courses.remove('AAA F111');
    (courses['CS F351'] as Map)['t'] = 'Theory of Computation';
    courses.remove('CCC F311');
    j['sem'] = '2025-2';
    j['events'] = [
      {'from': '2026-01-12', 'title': 'Instruction begins', 'kind': 'term'},
      {'from': '2026-04-30', 'title': 'Last day of classes', 'kind': 'term'},
    ];
    return Timetable.fromJson(j);
  }

  @override
  Future<List<TtSemInfo>> pastSemesters(String campus) async => [
    const TtSemInfo(sem: '2025-2', chunks: 1, publishedAt: 0, marker: 1),
  ];

  @override
  Future<Timetable?> semester(String campus, String sem, {bool fresh = false}) async => _t;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
  });

  Future<CalendarStore> store({bool second = false}) async {
    final cal = CalendarStore(MemBox(), profile: 1);
    await cal.adopt('goa', '2026-1');
    await cal.addCourse(fakeTimetable().courses[_aaa]!, [
      '$_aaa|L1',
      '$_aaa|T1',
    ]);
    return cal;
  }

  Timetable two() {
    final j = fakeTimetable().toJson();
    ((((j['courses'] as Map)[_aaa] as Map)['sec']) as List).add({
      'ty': 'L',
      'no': 2,
      'prof': ['B Teacher'],
      'room': 'F202',
      'slots': [
        {'d': 2, 's': 660, 'e': 720},
      ],
    });
    return Timetable.fromJson(j);
  }

  Future<void> run(
    WidgetTester t,
    String name, {
    Timetable? tt,
    bool published = true,
    DateTime? now,
    TimetableAdminStore? past,
    Future<void> Function(WidgetTester t)? open,
  }) async {
    final cal = await store();
    final errors = await renderScreen(
      t,
      name,
      () {
        // 7B: every render starts on Month, whatever an earlier one tapped.
        unawaited(Hive.box(deviceBoxName).delete(habitCalViewKey));
        return CalendarPage(
        today: now ?? _now,
        timetables: FakeTimetableStore(
          published ? (tt ?? fakeTimetable()) : null,
        ),
        campus: 'goa',
        calendar: cal,
        prefs: MemBox(),
        pastStore: past,
      );
      },
      open: open,
    );
    expect(errors, isEmpty, reason: name);
  }

  Future<void> tab(WidgetTester t, String n) => t.tap(find.text(n));

  testWidgets(
    'cal_month',
    (t) => run(
      t,
      'cal_month',
      // An upcoming campus date joins Next up.
      open: (t) async =>
          expect(find.text('Founders day'), findsOneWidget),
    ),
  );
  testWidgets(
    'cal_unpublished',
    (t) => run(t, 'cal_unpublished', published: false),
  );
  testWidgets(
    'cal_week',
    (t) => run(
      t,
      'cal_week',
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        final m = find.ancestor(of: find.text(_aaa).first, matching: find.byType(Material));
        expect(t.widget<Material>(m.first).color, AppPalette.of(t.element(find.byType(CalendarPage))).surface); // live class: not dimmed
      },
    ),
  );
  testWidgets('cal_day', (t) => run(t, 'cal_day', open: (t) => tab(t, 'Day')));
  // Wednesday 4 Mar 2026: before the live semester (from 3 Aug), inside 2025-2.
  final march = DateTime(2026, 3, 4, 10, 30);
  testWidgets(
    'cal_past_week',
    (t) => run(
      t,
      'cal_past_week',
      now: march,
      past: _PastStore(),
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        expect(find.text('CS F351'), findsWidgets);
        // Past class is dimmed (sunken fill); a live one is not.
        Color fill(String c) => t
            .widget<Material>(find.ancestor(of: find.text(c).first, matching: find.byType(Material)).first)
            .color!;
        expect(fill('CS F351'), AppPalette.of(t.element(find.byType(CalendarPage))).surfaceSunken);
      },
    ),
  );
  testWidgets(
    'cal_past_day',
    (t) => run(
      t,
      'cal_past_day',
      now: march,
      past: _PastStore(),
      open: (t) async {
        await tab(t, 'Day');
        await settle(t);
        expect(find.text('CS F351'), findsWidgets);
      },
    ),
  );
  testWidgets(
    'cal_class',
    (t) => run(
      t,
      'cal_class',
      tt: two(),
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        await t.tap(find.text(_aaa).first);
      },
    ),
  );
  testWidgets(
    'cal_change_time',
    (t) => run(
      t,
      'cal_change_time',
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        await t.tap(find.text(_aaa).first);
        await settle(t);
        await t.tap(find.text('Change time, only for me'));
      },
    ),
  );
  testWidgets(
    'cal_remove',
    (t) => run(
      t,
      'cal_remove',
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        await t.tap(find.text(_aaa).first);
        await settle(t);
        await t.tap(find.text('Remove from my timetable'));
      },
    ),
  );
  testWidgets(
    'cal_add',
    (t) => run(t, 'cal_add', open: (t) => t.tap(find.byTooltip('Add'))),
  );

  // Exam week (Mon 12 Oct is AAA F111's published midsem). These run last:
  // they leave dated Marks parts in the shared box, which Month would list.
  final examWeek = DateTime(2026, 10, 12, 8);

  Future<void> examParts(WidgetTester t) => t.runAsync(
    () => saveEvaluative(
      Evaluative(
        courseId: 'ZZZ F999',
        name: 'Midsem',
        weight: 30,
        parts: [EvalPart(name: 'Midsem', outOf: 90, date: '2026-10-12')],
      ),
      key: 'zzz-midsem',
    ),
  );

  testWidgets('cal_exam_week', (t) async {
    await examParts(t);
    await run(
      t,
      'cal_exam_week',
      now: examWeek,
      tt: fakeTimetable(midsemWeek: true),
      open: (t) => tab(t, 'Week'),
    );
  });
  testWidgets('cal_exam_time', (t) async {
    await examParts(t);
    await run(
      t,
      'cal_exam_time',
      now: examWeek,
      tt: fakeTimetable(midsemWeek: true),
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        await t.tap(find.textContaining('ZZZ F999 · Midsem'));
        await settle(t);
        await t.tap(find.text('ZZZ F999 · Midsem').last);
      },
    );
  });
  testWidgets('cal_exam_campus', (t) async {
    await examParts(t);
    await run(
      t,
      'cal_exam_campus',
      now: examWeek,
      tt: fakeTimetable(midsemWeek: true),
      open: (t) async {
        await tab(t, 'Week');
        await settle(t);
        await t.tap(find.textContaining('Midsem exams').first);
      },
    );
  });
}

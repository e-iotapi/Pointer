import 'dart:io';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page.dart';
import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../helpers/fake_timetable.dart';

// Mon 12 Oct 2026 is AAA F111's published midsem (9:30-11:00).
final _now = DateTime(2026, 10, 12, 8);
const _aaa = 'AAA F111';

Evaluative _marks() => Evaluative(
  courseId: _aaa,
  name: 'Tests',
  weight: 30,
  parts: [
    EvalPart(name: 'Midsem', outOf: 90, date: '2026-10-12'),
    EvalPart(name: 'Quiz 1', outOf: 10, date: '2026-10-14'),
  ],
);

Evaluative _other() => Evaluative(
  courseId: 'ZZZ F999',
  name: 'Midsem',
  weight: 30,
  parts: [EvalPart(name: 'Midsem', outOf: 90, date: '2026-10-12')],
);

CalendarEntry _entry(String course, String label, String date) => CalendarEntry(
  date: DateTime.parse(date),
  label: label,
  courseId: course,
  weight: 10,
  graded: false,
);

void main() {
  group('marksInSpan', () {
    final t = fakeTimetable();
    const s = CalendarState();
    List<Occurrence> occs(CalendarState st) =>
        expandOccurrences(t, st, from: '2026-10-12', to: '2026-10-18');

    test('a published exam on the same date hides the all-day duplicate', () {
      final st = s.copy(
        picks: {
          _aaa: ['$_aaa|L1'],
        },
      );
      final r = marksInSpan(
        t,
        st,
        [
          _entry(_aaa, 'Midsem', '2026-10-12'),
          _entry(_aaa, 'Quiz 1', '2026-10-14'),
        ],
        occs(st),
        from: '2026-10-12',
        to: '2026-10-18',
      );
      expect(r.allDay.map((e) => e.label), ['Quiz 1']);
      expect(r.timed, isEmpty);
    });

    test(
      'a course not in my timetable still shows its published exam, once',
      () {
        final o = occs(s);
        expect(o.where((x) => x.kind == OccKind.midsem), isEmpty);
        final r = marksInSpan(
          t,
          s,
          [_entry(_aaa, 'Midsem', '2026-10-12')],
          o,
          from: '2026-10-12',
          to: '2026-10-18',
        );
        expect(r.allDay, isEmpty);
        expect(r.timed.single.kind, OccKind.midsem);
        expect((r.timed.single.start, r.timed.single.end), (570, 660));
      },
    );

    test(
      'other dates and other courses stay all-day; the span bounds apply',
      () {
        final r = marksInSpan(
          t,
          s,
          [
            _entry('ZZZ F999', 'Midsem', '2026-10-12'),
            _entry(_aaa, 'Quiz 1', '2026-10-14'),
            _entry(_aaa, 'Quiz 2', '2026-10-25'),
          ],
          const [],
          from: '2026-10-12',
          to: '2026-10-18',
        );
        expect(r.allDay.map((e) => e.label), ['Midsem', 'Quiz 1']);
        expect(r.timed, isEmpty);
      },
    );

    test('a time the student gave makes a timed mark block', () {
      final st = s.copy(
        markTimes: {
          markKey('ZZZ F999', 'Midsem', '2026-10-12'): (s: 600, e: 660),
        },
      );
      final r = marksInSpan(
        t,
        st,
        [
          _entry('ZZZ F999', 'Midsem', '2026-10-12'),
          _entry(_aaa, 'Quiz 1', '2026-10-14'),
        ],
        const [],
        from: '2026-10-12',
        to: '2026-10-18',
      );
      expect(r.allDay.map((e) => e.label), ['Quiz 1']);
      final m = r.timed.single;
      expect(
        (m.kind, m.courseId, m.title, m.start, m.end),
        (OccKind.mark, 'ZZZ F999', 'Midsem', 600, 660),
      );
    });

    test('hidden exams of a course are not brought back by Marks', () {
      final st = s.copy(examsOff: {_aaa});
      final r = marksInSpan(
        t,
        st,
        [_entry(_aaa, 'Midsem', '2026-10-12')],
        const [],
        from: '2026-10-12',
        to: '2026-10-18',
      );
      expect(r.timed, isEmpty);
      expect(r.allDay, hasLength(1));
    });
  });

  test('a mark time round-trips through the store and clears', () async {
    final box = MemBox();
    final cal = CalendarStore(box, profile: 1);
    await cal.adopt('goa', '2026-1');
    final k = markKey('ZZZ F999', 'Midsem', '2026-10-12');
    await cal.setMarkTime(k, s: 600, e: 660);
    expect(CalendarStore(box, profile: 1).state.markTimes[k], (s: 600, e: 660));
    await expectLater(cal.setMarkTime(k, s: 700, e: 650), throwsStateError);
    await cal.clearMarkTime(k);
    expect(CalendarStore(box, profile: 1).state.markTimes, isEmpty);
  });

  group('Week', () {
    late MemBox box;
    late CalendarStore cal;
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_exam');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      registerMarksAdapters();
      await Sync.openBoxes();
      box = MemBox();
      cal = CalendarStore(box, profile: 1);
      await cal.adopt('goa', '2026-1');
      await cal.addCourse(fakeTimetable().courses[_aaa]!, [
        '$_aaa|L1',
        '$_aaa|T1',
      ]);
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
    });

    Future<void> pump(
      WidgetTester t, {
      Size size = const Size(390, 844),
      bool week = true,
    }) async {
      await t.runAsync(() async {
        await saveEvaluative(_marks());
        await saveEvaluative(_other());
      });
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: CalendarPage(
            today: _now,
            timetables: FakeTimetableStore(fakeTimetable(midsemWeek: true)),
            campus: 'goa',
            calendar: cal,
          ),
        ),
      );
      await t.pumpAndSettle();
      if (!week) return;
      await t.tap(find.text('Week'));
      await t.pumpAndSettle();
    }

    testWidgets(
      'a Month eval opens the same sheet as in Week, not the course',
      (t) async {
        await pump(t, week: false);
        await t.tap(find.text('ZZZ F999').last);
        await t.pumpAndSettle();
        expect(find.text('Save time'), findsOneWidget, reason: 'Marks date');
        await t.tapAt(const Offset(195, 40));
        await t.pumpAndSettle();
        await t.tap(find.text(_aaa).first); // its Midsem, from the timetable
        await t.pumpAndSettle();
        expect(find.text('DATE'), findsOneWidget, reason: 'published exam');
        expect(find.byType(CalendarPage), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'exams name their course; the published midsem has no all-day twin',
      (t) async {
        await pump(t);
        expect(
          find.text('Intro Widgets Midsem'),
          findsOneWidget,
        ); // the timed block
        expect(find.textContaining('$_aaa · Midsem'), findsNothing);
        expect(find.textContaining('ZZZ F999 · Midsem'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'a Marks date is "Added by you"; a time moves it onto the grid',
      (t) async {
        await pump(t);
        await t.tap(find.textContaining('ZZZ F999 · Midsem'));
        await t.pumpAndSettle();
        expect(find.text('Added by you'), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'all-day sheet');
        await t.tap(find.text('ZZZ F999 · Midsem').last);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'time sheet');
        expect(find.text('Save time'), findsOneWidget);
        await t.enterText(find.byType(TextField).at(0), '10:00 AM');
        await t.enterText(find.byType(TextField).at(1), '11:00 AM');
        await t.tap(find.text('Save time'));
        await t.pumpAndSettle();
        final k = markKey('ZZZ F999', 'Midsem', '2026-10-12');
        expect(cal.state.markTimes[k], (s: 600, e: 660));
        expect(find.textContaining('ZZZ F999 · Midsem'), findsNothing);
        expect(find.text('ZZZ F999'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('a bad mark time says so and saves nothing', (t) async {
      await pump(t);
      await t.tap(find.textContaining('ZZZ F999 · Midsem'));
      await t.pumpAndSettle();
      await t.tap(find.text('ZZZ F999 · Midsem').last);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).at(0), '11:00 AM');
      await t.enterText(find.byType(TextField).at(1), '10:00 AM');
      await t.tap(find.text('Save time'));
      await t.pumpAndSettle();
      expect(find.text('End must be after start'), findsOneWidget);
      expect(cal.state.markTimes, isEmpty);
    });

    testWidgets(
      'a campus all-day line opens to its whole title in place',
      (t) async {
        await pump(t);
        Text line() => t.widget<Text>(find.textContaining('Midsem exams').first);
        expect(line().maxLines, 1);
        await t.tap(find.textContaining('Midsem exams').first);
        await t.pumpAndSettle();
        expect(line().maxLines, isNull);
        expect(find.text('Academic calendar · campus-wide'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('seven columns at 320 with exams leave no overflow', (t) async {
      await pump(t, size: const Size(320, 640));
      expect(t.takeException(), isNull);
    });
  });

  group('a course\'s own exam date (QA-16)', () {
    final t = fakeTimetable();
    final st = const CalendarState().copy(
      picks: {
        _aaa: ['$_aaa|L1'],
      },
    );
    List<CalendarEntry> mk(List<Evaluative> ev) => calendarEntries(ev);
    Evaluative pub(String name, String date, {String? src = 'c1'}) => Evaluative(
      courseId: _aaa,
      name: name,
      weight: 30,
      sourceId: src,
      parts: [EvalPart(name: '', outOf: 90, date: date)],
    );
    List<Occurrence> week(Map<(String, OccKind), String> own, CalendarState s) =>
        expandOccurrences(t, s, from: '2026-10-12', to: '2026-10-25', examDates: own);

    test('moved midsem: one Month entry, Week block on the new date, published time', () {
      final all = mk([pub('Midsem', '2026-10-15')]);
      final own = examDates(all);
      final month = evalEntries(t, st, all, own).where((e) => e.courseId == _aaa && e.label == 'Midsem');
      expect(month.map((e) => (dayStr(e.date), e.time)), [('2026-10-15', '9:30 AM')]);
      final occs = week(own, st).where((o) => o.kind == OccKind.midsem).toList();
      expect(occs.map((o) => (o.date, o.start, o.end, o.id)), [('2026-10-15', 570, 660, '$_aaa|mid|2026-10-12')]);
      final r = marksInSpan(t, st, all, week(own, st), from: '2026-10-12', to: '2026-10-25');
      expect(r.allDay, isEmpty);
      expect(r.timed, isEmpty);
    });

    test('same date: one entry, as today', () {
      final all = mk([pub('Midsem', '2026-10-12')]);
      final own = examDates(all);
      expect(evalEntries(t, st, all, own).where((e) => e.courseId == _aaa && e.label == 'Midsem'), hasLength(1));
      expect(week(own, st).where((o) => o.kind == OccKind.midsem).single.date, '2026-10-12');
    });

    test('compre moves; "Mid-Sem Exam" is a midsem; "Quiz 1" is untouched', () {
      expect(examKindOf('Mid-Sem Exam'), OccKind.midsem);
      expect(examKindOf('Mid Term'), OccKind.midsem);
      final all = mk([pub('Compre', '2026-12-12'), pub('Quiz 1', '2026-10-20')]);
      final own = examDates(all);
      expect(own, {(_aaa, OccKind.compre): '2026-12-12'});
      final month = evalEntries(t, st, all, own).where((e) => e.courseId == _aaa);
      expect(month.map((e) => (dayStr(e.date), e.label)), [
        ('2026-10-12', 'Midsem'),
        ('2026-10-20', 'Quiz 1'),
        ('2026-12-12', 'Compre'),
      ]);
    });

    test('a student\'s own component never moves the exam', () {
      final all = mk([pub('Midsem', '2026-10-15', src: null)]);
      expect(examDates(all), isEmpty);
    });

    test('examsOff hides the published part in the Month and the Week (A6-01)', () {
      final off = st.copy(examsOff: {_aaa});
      final all = mk([pub('Midsem', '2026-10-15'), pub('Quiz 1', '2026-10-20')]);
      final own = examDates(all);
      expect(week(own, off).where((o) => o.kind == OccKind.midsem), isEmpty);
      final month = evalEntries(t, off, all, own).where((e) => e.courseId == _aaa);
      expect(month.map((e) => e.label), ['Quiz 1']);
      final r = marksInSpan(t, off, all, week(own, off), from: '2026-10-12', to: '2026-10-25');
      expect(r.timed, isEmpty);
      expect(r.allDay.map((e) => e.label), ['Quiz 1']);
    });

    test('midsem-kind parts on two days leave the published date', () {
      final all = mk([pub('Midsem', '2026-10-16'), pub('Mid-Sem Makeup', '2026-10-14')]);
      final own = examDates(all);
      expect(own, isEmpty);
      final occs = week(own, st);
      expect(occs.where((o) => o.kind == OccKind.midsem).single.date, '2026-10-12');
      final r = marksInSpan(t, st, all, occs, from: '2026-10-12', to: '2026-10-25');
      expect(r.allDay.map((e) => dayStr(e.date)), ['2026-10-14', '2026-10-16']);
    });

    test('a published Midsem with two parts on one day moves', () {
      final ev = Evaluative(
        courseId: _aaa,
        name: 'Midsem',
        weight: 30,
        sourceId: 'c1',
        parts: [
          EvalPart(name: 'A', outOf: 45, date: '2026-10-15'),
          EvalPart(name: 'B', outOf: 45, date: '2026-10-15'),
        ],
      );
      final all = mk([ev]);
      final own = examDates(all);
      expect(own, {(_aaa, OccKind.midsem): '2026-10-15'});
      final month = evalEntries(t, st, all, own).where((e) => e.courseId == _aaa && e.label == 'Midsem');
      expect(month.map((e) => dayStr(e.date)), ['2026-10-15']);
    });
  });
}

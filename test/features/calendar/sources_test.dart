import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/features/calendar/sources/exams_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/timetable_source.dart';
import 'package:flutter_test/flutter_test.dart';

const _q = CalQuery(from: '2026-09-07', to: '2026-12-20', today: '2026-09-10');

final _tt = Timetable(
  campus: 'goa',
  sem: '2026-1',
  publishedAt: 1,
  marker: 1,
  events: const [
    AcademicEvent('2026-09-07', 'Instruction begins', 'term'),
    AcademicEvent('2026-12-01', 'Last day of classes', 'term'),
  ],
  courses: {
    'CS F111': TtCourse(
      id: 'CS F111',
      title: 'Computer Programming',
      mid: const TtExam('2026-10-20', 540, 630),
      compre: const TtExam('2026-12-10', 540, 720),
      sections: const [
        TtSection(
          ty: 'L',
          no: 1,
          room: 'F101',
          slots: [TtSlot(1, 540, 590), TtSlot(3, 540, 590)],
        ),
        TtSection(ty: 'T', no: 2, slots: [TtSlot(4, 600, 650)]),
      ],
    ),
    'MATH F111': TtCourse(
      id: 'MATH F111',
      title: 'Maths I',
      mid: const TtExam('2026-10-21', 540, 630),
      sections: const [
        TtSection(ty: 'L', no: 1, slots: [TtSlot(2, 660, 710)]),
      ],
    ),
  },
);

final _picks = {
  'CS F111': ['CS F111|L1', 'CS F111|T2'],
};

List<CalendarEntry> _marks(List<EvalPart> parts, {String course = 'CS F111'}) =>
    calendarEntries([
      Evaluative(courseId: course, name: 'Labs', weight: 10, parts: parts),
    ]);

/// Every field of an [Occurrence]; it has no `==`.
List<Object?> _f(Object? x) => switch (x) {
  Occurrence o => [
    o.id,
    o.courseId,
    o.title,
    o.kind,
    o.date,
    o.start,
    o.end,
    o.room,
    o.sectionKey,
    o.prof,
    o.edited,
    o.stale,
  ],
  CalendarEntry e => [
    e.date,
    e.label,
    e.courseId,
    e.weight,
    e.graded,
    e.time,
    e.kind,
  ],
  _ => [x],
};

void _sameClass(CalItem i, Occurrence o) {
  expect(i.id, 'tt:${o.id}');
  expect(i.kind, CalKind.cls);
  expect(
    (i.courseId, i.title, i.date, i.start, i.end),
    (o.courseId, o.title, o.date, o.start, o.end),
  );
  expect(i.allDay, isFalse);
  expect(_f(i.payload), _f(o));
}

void main() {
  group('timetable source', () {
    test(
      'student with picks: the classes equal expandOccurrences, field by field',
      () {
        final s = CalendarState(
          sem: '2026-1',
          picks: _picks,
          removed: {'CS F111|L1|1-540|2026-09-14'},
        );
        final src = TimetableSource(() => _tt, () => s);
        final want =
            expandOccurrences(
              _tt,
              s,
              from: _q.from,
              to: _q.to,
            ).where((o) => o.kind == OccKind.cls).toList();
        final got = src.items(_q);
        expect(got, isNotEmpty);
        expect(got.length, want.length);
        for (final (i, o) in want.indexed) {
          _sameClass(got[i], o);
        }
        expect(
          got.any(
            (i) =>
                i.date == '2026-09-14' &&
                i.start == 540 &&
                i.title.contains('Programming'),
          ),
          isFalse,
        );
        // The repeat is the slot weekly, ending with classwork, minus the hidden day.
        final first = got.firstWhere((i) => i.id.contains('|1-540|'));
        expect(first.repeat!.isoWeekday, 1);
        expect(first.repeat!.until, '2026-12-01');
        expect(first.repeat!.exceptions, {'2026-09-14'});
      },
    );

    test('a moved slot and a repeat-until are kept', () {
      final s = CalendarState(
        sem: '2026-1',
        picks: _picks,
        slotOverrides: {'CS F111|L1|1-540': (d: 5, s: 800, e: 850)},
        repeatUntil: {'CS F111': '2026-10-01'},
      );
      final got = TimetableSource(() => _tt, () => s).items(_q);
      final want =
          expandOccurrences(
            _tt,
            s,
            from: _q.from,
            to: _q.to,
          ).where((o) => o.kind == OccKind.cls).toList();
      expect(
        [for (final i in got) _f(i.payload)],
        [for (final o in want) _f(o)],
      );
      expect(
        got
                .map((i) => i.date)
                .reduce((a, b) => a.compareTo(b) > 0 ? a : b)
                .compareTo('2026-10-01') <=
            0,
        isTrue,
      );
      expect(got.firstWhere((i) => i.start == 800).repeat!.until, '2026-10-01');
    });

    test('no timetable: nothing', () {
      expect(
        TimetableSource(() => null, () => const CalendarState()).items(_q),
        isEmpty,
      );
    });
  });

  group('exams source', () {
    test(
      'student with picks and a Marks part with a time: items equal today\'s week data',
      () {
        final s = CalendarState(
          sem: '2026-1',
          picks: _picks,
          markTimes: {
            markKey('CS F111', 'Lab 2', '2026-09-29'): (s: 840, e: 900),
          },
        );
        final all = _marks([
          EvalPart(name: 'Lab 1', outOf: 5, date: '2026-09-22'),
          EvalPart(name: 'Lab 2', outOf: 5, date: '2026-09-29'),
        ]);
        final src = ExamsSource(() => _tt, () => s, null, () => all);
        final occs = expandOccurrences(
          _tt,
          s,
          from: _q.from,
          to: _q.to,
          examDates: examDates(all),
        );
        final m = marksInSpan(_tt, s, all, occs, from: _q.from, to: _q.to);
        final exams =
            occs
                .where(
                  (o) => o.kind == OccKind.midsem || o.kind == OccKind.compre,
                )
                .toList();
        final got = src.items(_q);
        expect(got.length, exams.length + m.timed.length + m.allDay.length);
        expect(got.every((i) => i.kind == CalKind.eval), isTrue);
        expect(
          [for (final i in got) _f(i.payload)],
          [
            for (final x in [...exams, ...m.timed, ...m.allDay]) _f(x),
          ],
        );
        for (final i in got) {
          switch (i.payload) {
            case final Occurrence o:
              expect(
                (i.courseId, i.title, i.date, i.start, i.end),
                (o.courseId, o.title, o.date, o.start, o.end),
              );
            case final CalendarEntry e:
              expect(
                (i.courseId, i.title, i.start, i.end),
                (e.courseId, e.label, null, null),
              );
              expect(
                i.date,
                '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}-${e.date.day.toString().padLeft(2, '0')}',
              );
          }
        }
        expect(
          got.map((i) => i.id),
          containsAll([
            'ev:CS F111|mid',
            'ev:CS F111|compre',
            'ev:CS F111|Lab 2|2026-09-29',
            'ev:CS F111|Lab 1|2026-09-22',
          ]),
        );
        expect(
          got.firstWhere((i) => i.id == 'ev:CS F111|Lab 2|2026-09-29').start,
          840,
        );
        expect(
          got.firstWhere((i) => i.id == 'ev:CS F111|Lab 1|2026-09-22').allDay,
          isTrue,
        );
      },
    );

    test(
      'a role holder\'s exam date overrides the published one; Month entries equal evalEntries',
      () {
        final s = CalendarState(sem: '2026-1', picks: _picks);
        final all = calendarEntries([
          Evaluative(
            courseId: 'CS F111',
            name: 'Midsem',
            weight: 30,
            sourceId: 'x',
            parts: [EvalPart(name: 'Midsem', outOf: 100, date: '2026-10-22')],
          ),
        ]);
        final src = ExamsSource(() => _tt, () => s, null, () => all);
        final mid = src.items(_q).singleWhere((i) => i.id == 'ev:CS F111|mid');
        expect(mid.date, '2026-10-22');
        final want = evalEntries(_tt, s, all, examDates(all));
        expect(src.entries().map(_f), want.map(_f));
        expect(src.mark('2026-10-22'), isNotNull);
        expect(src.mark('2026-10-23'), isNull);
      },
    );

    test(
      'course not in the timetable: a Marks part stays all-day, no exam is invented',
      () {
        final s = CalendarState(sem: '2026-1', picks: _picks);
        final all = _marks([
          EvalPart(name: 'Quiz', outOf: 10, date: '2026-09-30'),
        ], course: 'PHY F110');
        final got = ExamsSource(() => _tt, () => s, null, () => all).items(_q);
        final m = marksInSpan(
          _tt,
          s,
          all,
          expandOccurrences(_tt, s, from: _q.from, to: _q.to),
          from: _q.from,
          to: _q.to,
        );
        expect(m.allDay.length, 1);
        expect(
          got.where((i) => i.courseId == 'PHY F110').single.id,
          'ev:PHY F110|Labs|2026-09-30',
        );
        expect(got.any((i) => i.courseId == 'MATH F111'), isFalse);
      },
    );

    test('exams off for a course: its published exams are gone', () {
      final s = CalendarState(
        sem: '2026-1',
        picks: _picks,
        examsOff: {'CS F111'},
      );
      final got = ExamsSource(
        () => _tt,
        () => s,
        null,
        () => const [],
      ).items(_q);
      expect(got, isEmpty);
    });

    test(
      'unpicked course with a Marks part on its exam date: Week and Month differ',
      () {
        final s = CalendarState(sem: '2026-1', picks: _picks);
        final all = _marks([
          EvalPart(name: 'Quiz', outOf: 10, date: '2026-10-21'),
        ], course: 'MATH F111');
        final src = ExamsSource(() => _tt, () => s, null, () => all);
        // Week: the published exam as a timed block, the part not repeated.
        expect(
          src
              .items(_q)
              .where((i) => i.courseId == 'MATH F111')
              .map((i) => i.id),
          ['ev:MATH F111|mid'],
        );
        // Month: only the Marks part (the course is not on the calendar).
        expect(
          src
              .entries()
              .where((e) => e.courseId == 'MATH F111')
              .map((e) => e.label),
          ['Labs'],
        );
      },
    );

    test('rows itemId for a published exam equals items', () {
      final s = CalendarState(sem: '2026-1', picks: _picks);
      final src = ExamsSource(() => _tt, () => s, null, () => const []);
      final ids = src.items(_q).map((i) => i.id).toSet();
      final rows = src.rows(_q).map((r) => r.itemId).toList();
      expect(rows, containsAll(['ev:CS F111|mid', 'ev:CS F111|compre']));
      expect(ids.containsAll(rows.cast<String>()), isTrue);
    });
  });
}

import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/sources/campus_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/mine_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/notice_source.dart';
import 'package:flutter_test/flutter_test.dart';

const _q = CalQuery(from: '2026-09-07', to: '2026-12-20', today: '2026-09-10');

final _tt = Timetable(
  campus: 'goa',
  sem: '2026-1',
  publishedAt: 1,
  marker: 1,
  events: const [
    AcademicEvent('2026-09-07', 'Instruction begins', 'term'),
    AcademicEvent('2026-09-05', 'Orientation', 'term', to: '2026-09-09'),
    AcademicEvent('2026-10-02', 'Gandhi Jayanti', 'holiday'),
    AcademicEvent('2026-12-01', 'Compre', 'exam', to: '2026-12-10'),
  ],
  courses: const {},
);

void main() {
  group('campus source', () {
    final src = CampusSource(() => _tt, () => const CalendarState());

    test(
      'every event is an all-day event item, multi-day kept; overlap, not start, picks',
      () {
        final all = src.items(_q);
        expect(all.map((i) => i.title), [
          'Instruction begins',
          'Orientation',
          'Gandhi Jayanti',
          'Compre',
        ]);
        expect(all.every((i) => i.kind == CalKind.event && i.allDay), isTrue);
        final o = all.firstWhere((i) => i.title == 'Orientation');
        expect((o.date, o.endDate), ('2026-09-05', '2026-09-09'));
        // Starts before q.from, still in range.
        expect(
          src
              .items(
                const CalQuery(
                  from: '2026-09-07',
                  to: '2026-09-07',
                  today: 'x',
                ),
              )
              .map((i) => i.title),
          ['Instruction begins', 'Orientation'],
        );
        expect(
          src.items(
            const CalQuery(from: '2026-11-01', to: '2026-11-30', today: 'x'),
          ),
          isEmpty,
        );
      },
    );

    test('dots equal the page\'s dotted loop', () {
      final dotted = {
        for (final ev in _tt.events)
          for (var d = ev.from; d.compareTo(ev.last) <= 0; d = addDays(d, 1)) d,
      };
      for (
        var d = '2026-09-01';
        d.compareTo('2026-12-15') <= 0;
        d = addDays(d, 1)
      ) {
        expect(src.mark(d) != null, dotted.contains(d), reason: d);
      }
    });

    test('rows: a selected day, and Next up from today', () {
      expect(
        src
            .rows(
              const CalQuery(from: '2026-09-07', to: '2026-09-07', today: 'x'),
            )
            .map((r) => r.label),
        ['Instruction begins', 'Orientation'],
      );
      final up = src.rows(
        const CalQuery(
          from: '2026-09-10',
          to: '2099-01-01',
          today: '2026-09-10',
        ),
      );
      expect(up.map((r) => r.label), ['Gandhi Jayanti', 'Compre']);
      expect(up.first.sort, lessThan(0));
    });

    test('no timetable: nothing', () {
      expect(
        CampusSource(() => null, () => const CalendarState()).items(_q),
        isEmpty,
      );
    });
  });

  group('mine source', () {
    const weekly = CalendarCustom(
      id: 'a1',
      title: 'Gym',
      d: 3,
      s: 600,
      e: 660,
      from: '2026-09-07',
      until: '2026-09-30',
    );
    const once = CalendarCustom(
      id: 'b2',
      title: 'Viva',
      d: 1,
      s: 700,
      e: 730,
      from: '2026-10-05',
      once: true,
      room: 'C1',
    );
    const own = CalendarCustom(
      id: 'c3',
      title: 'Own times',
      d: 2,
      s: 540,
      e: 590,
      from: '2026-09-07',
      until: '2026-09-15',
      course: 'PHY F110',
    );
    final s = const CalendarState(custom: [weekly, once, own]);
    final src = MineSource(() => null, () => s);

    test('items equal today\'s custom occurrences, field by field', () {
      final want =
          expandOccurrences(
            null,
            s,
            from: _q.from,
            to: _q.to,
          ).where((o) => o.kind == OccKind.custom).toList();
      final got = src.items(_q);
      expect(got.length, want.length);
      expect(got.length, 4 + 1 + 2);
      for (final (i, o) in want.indexed) {
        final it = got[i];
        expect(
          (it.title, it.date, it.start, it.end),
          (o.title, o.date, o.start, o.end),
        );
        expect((it.payload as Occurrence).id, o.id);
        expect(it.courseId, o.courseId.isEmpty ? null : o.courseId);
      }
    });

    test('ids, kinds and the repeat rule', () {
      final got = src.items(_q);
      final g = got.firstWhere((i) => i.title == 'Gym');
      expect(
        (g.id, g.kind, g.repeat!.isoWeekday, g.repeat!.until),
        ('my:a1|2026-09-09', CalKind.event, 3, '2026-09-30'),
      );
      final v = got.firstWhere((i) => i.title == 'Viva');
      expect(v.id, 'my:b2|2026-10-05');
      expect(v.repeat, isNull);
      final c = got.firstWhere((i) => i.title == 'Own times');
      expect((c.kind, c.courseId), (CalKind.cls, 'PHY F110'));
    });

    test('only the range asked for', () {
      expect(
        src
            .items(
              const CalQuery(from: '2026-10-05', to: '2026-10-05', today: 'x'),
            )
            .map((i) => i.title),
        ['Viva'],
      );
    });
  });

  group('notice source: the banner conditions', () {
    NoticeState n({
      bool added = false,
      Object? error,
      bool published = true,
      bool loaded = true,
      bool canLoad = true,
    }) => (
      added: added,
      error: error,
      published: published,
      loaded: loaded,
      canLoad: canLoad,
    );
    List<String> ids(NoticeState s) =>
        NoticeSource(
          () => null,
          () => const CalendarState(),
          () => s,
        ).rows(_q).map((r) => r.itemId!).toList();

    test('table', () {
      expect(ids(n()), isEmpty);
      expect(ids(n(added: true)), ['notice:added']);
      expect(ids(n(published: false, error: 'x')), ['notice:error']);
      expect(ids(n(published: true, error: 'x')), isEmpty);
      expect(ids(n(published: false)), ['notice:unpublished']);
      expect(ids(n(published: false, loaded: false)), isEmpty);
      expect(ids(n(published: false, canLoad: false)), isEmpty);
      expect(ids(n(added: true, published: false, error: 'x')), [
        'notice:added',
        'notice:error',
      ]);
    });

    test('the actions the rows name', () async {
      var ok = 0, retry = 0;
      final src = NoticeSource(
        () => null,
        () => const CalendarState(),
        () => n(added: true, published: false, error: 'x'),
        onGotIt: () async => ok++,
        onTryAgain: () async => retry++,
      );
      final rows = src.rows(_q);
      await src.actionFor(rows[0].actionId!)!.run!();
      await src.actionFor(rows[1].actionId!)!.run!();
      expect((ok, retry), (1, 1));
      expect(src.items(_q), isEmpty);
    });
  });
}

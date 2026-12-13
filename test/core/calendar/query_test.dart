import 'package:cgpa_calculator/core/calendar/filter.dart';
import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/query.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:flutter_test/flutter_test.dart';

CalItem _i(
  String id,
  CalKind k,
  String date, {
  int? s,
  int? e,
  String? endDate,
}) => CalItem(
  id: id,
  kind: k,
  title: id,
  date: date,
  start: s,
  end: e,
  endDate: endDate,
);

class _Src extends CalendarSource {
  _Src(this.id, this.list);
  @override
  final String id;
  final List<CalItem> list;
  @override
  List<CalItem> items(CalQuery q) => list;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

const _q = CalQuery(from: '2026-12-01', to: '2026-12-31', today: '2026-12-05');

void main() {
  final cls = _i('c', CalKind.cls, '2026-12-07', s: 540, e: 600);
  final ev = _i('e', CalKind.eval, '2026-12-07');
  final cal = _i('x', CalKind.event, '2026-12-07', endDate: '2026-12-09');

  test('expand sorts by date, all-day first, then start, then id', () {
    final late = _i('a', CalKind.cls, '2026-12-07', s: 600, e: 660);
    final out = expand([
      _Src('s', [late, cls, ev]),
      _Src('t', [cal]),
    ], _q);
    expect([for (final i in out) i.id], ['e', 'x', 'c', 'a']);
  });

  test('each filter keeps its kind; All keeps everything', () {
    final all = [cls, ev, cal];
    List<String> ids(CalFilter f) => [
      for (final i in applyFilter(all, f)) i.id,
    ];
    expect(ids(CalFilter.all), ['c', 'e', 'x']);
    expect(ids(CalFilter.evals), ['e']);
    expect(ids(CalFilter.classes), ['c']);
    expect(ids(CalFilter.events), ['x']);
    expect(showClassesFilter, isFalse);
  });

  test('Month never lists classes, whatever the filter', () {
    for (final f in CalFilter.values) {
      expect(
        monthRows([cls, ev, cal], f).any((i) => i.kind == CalKind.cls),
        isFalse,
      );
    }
    expect(monthRows([cls, ev, cal], CalFilter.all).length, 2);
  });

  test('a multi-day item is on each day of its range, not outside', () {
    expect(onDay([cal], '2026-12-06'), isEmpty);
    expect(onDay([cal], '2026-12-07'), [cal]);
    expect(onDay([cal], '2026-12-08'), [cal]);
    expect(onDay([cal], '2026-12-09'), [cal]);
    expect(onDay([cal], '2026-12-10'), isEmpty);
  });

  test('a timed item never crosses midnight', () {
    final bad = _i('b', CalKind.cls, '2026-12-07', s: 1380, e: 60);
    expect(clampDay(bad).end, 1440);
    expect(clampDay(cls).end, 600);
  });

  test('overlap columns: pair shares two lanes, the next block is alone', () {
    final a = _i('a', CalKind.cls, 'd', s: 540, e: 640);
    final b = _i('b', CalKind.cls, 'd', s: 600, e: 700);
    final c = _i('c', CalKind.cls, 'd', s: 700, e: 760);
    expect(layoutColumns([a, b, c]), [(0, 2), (1, 2), (0, 1)]);
  });

  test('clashes: overlap yes, touching ends no, evals count, all-day no', () {
    final cand = _i('n', CalKind.cls, '2026-12-07', s: 590, e: 650);
    expect(clashes(cand, [cls, ev]), [cls]);
    expect(
      clashes(_i('n', CalKind.cls, '2026-12-07', s: 600, e: 650), [cls]),
      isEmpty,
    );
    final exam = _i('m', CalKind.eval, '2026-12-07', s: 600, e: 720);
    expect(clashes(cand, [exam]), [exam]);
    expect(
      clashes(cand, [_i('o', CalKind.cls, '2026-12-08', s: 590, e: 650)]),
      isEmpty,
    );
  });

  test('freeSlots: gaps between busy items inside the grid', () {
    final other = _i('o', CalKind.cls, '2026-12-07', s: 720, e: 780);
    expect(freeSlots([cls, other, ev], '2026-12-07', const CalGrid()), [
      (480, 540),
      (600, 720),
      (780, 1080),
    ]);
    expect(freeSlots([], '2026-12-07', const CalGrid(open: 480, close: 540)), [
      (480, 540),
    ]);
  });

  group('edge cases', () {
    const d = '2026-12-07';
    CalItem c(String id, int s, int e, [CalKind k = CalKind.cls]) =>
        _i(id, k, d, s: s, e: e);

    test('clampDay: start is clamped first, so end never precedes it', () {
      final r = clampDay(c('a', 1500, 1560));
      expect((r.start, r.end), (1440, 1440));
      expect(clampDay(c('b', -30, 60)).start, 0);
      expect(clampDay(c('b', -30, 60)).end, 60);
    });

    test('a half-null item is all-day and does not crash', () {
      final half = CalItem(
        id: 'h',
        kind: CalKind.eval,
        title: 'h',
        date: d,
        start: 600,
      );
      expect(half.allDay, isTrue);
      expect(clampDay(half), same(half));
      expect(freeSlots([half], d, const CalGrid()), [(480, 1080)]);
    });

    test('zero-length item: no clash, no split', () {
      final z = c('z', 600, 600);
      expect(clashes(c('k', 590, 650), [z]), isEmpty);
      expect(clashes(z, [c('k', 590, 650)]), isEmpty);
      expect(freeSlots([z], d, const CalGrid()), [(480, 1080)]);
    });

    test('an empty or inverted grid has no free slot', () {
      expect(freeSlots([], d, const CalGrid(open: 600, close: 600)), isEmpty);
      expect(freeSlots([], d, const CalGrid(open: 700, close: 600)), isEmpty);
    });

    test('overlapping busy items merge; edges straddling the grid are cut', () {
      final items = [
        c('a', 540, 660),
        c('b', 600, 720),
        c('m', 420, 500),
        c('q', 1050, 1200),
      ];
      expect(freeSlots(items, d, const CalGrid()), [(500, 540), (720, 1050)]);
    });

    test('an evening quiz after close and a full-day busy', () {
      expect(
        freeSlots([c('q', 1140, 1200, CalKind.eval)], d, const CalGrid()),
        [(480, 1080)],
      );
      expect(freeSlots([c('all', 0, 1440)], d, const CalGrid()), isEmpty);
    });

    test('clashes: not the candidate itself, not events, not the next day', () {
      final k = c('k', 600, 660);
      expect(clashes(k, [k, c('e', 600, 660, CalKind.event)]), isEmpty);
      expect(
        clashes(k, [_i('n', CalKind.cls, '2026-12-08', s: 600, e: 660)]),
        isEmpty,
      );
      expect(clashes(k, [c('o', 630, 700)]).map((i) => i.id), ['o']);
    });
  });
}

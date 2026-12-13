import 'package:cgpa_calculator/core/calendar/filter.dart';
import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';

/// A timed item never crosses midnight: the start is clamped into 0..24:00,
/// and an end before it, or past 24:00, to 24:00.
CalItem clampDay(CalItem i) {
  final s0 = i.start, e = i.end;
  if (s0 == null || e == null) return i;
  final s = s0.clamp(0, 1440);
  final end = e >= s && e <= 1440 ? e : 1440;
  if (s == s0 && end == e) return i;
  return CalItem(
    id: i.id,
    kind: i.kind,
    title: i.title,
    date: i.date,
    courseId: i.courseId,
    start: s,
    end: end,
    endDate: i.endDate,
    repeat: i.repeat,
    payload: i.payload,
  );
}

int _byDay(CalItem a, CalItem b) {
  var c = a.date.compareTo(b.date);
  if (c != 0) return c;
  // All-day first, then by start.
  c = (a.start ?? -1).compareTo(b.start ?? -1);
  return c != 0 ? c : a.id.compareTo(b.id);
}

/// Every source's items for [q], filtered, clamped, sorted by date, then start
/// (all-day first), then id.
List<CalItem> expand(Iterable<CalendarSource> sources, CalQuery q) {
  final all = [
    for (final s in sources)
      for (final i in s.items(q)) clampDay(i),
  ];
  return applyFilter(all, q.filter)..sort(_byDay);
}

/// The items that fall on [day]: a multi-day item (`endDate`) covers each day
/// of its range.
List<CalItem> onDay(List<CalItem> items, String day) => [
  for (final i in items)
    if (i.date.compareTo(day) <= 0 && (i.endDate ?? i.date).compareTo(day) >= 0)
      i,
];

/// Where each of [timed] (timed items of one day, sorted by start) sits when
/// overlapping blocks share a column: its lane and how many lanes its cluster
/// has. Same algorithm as the Week view's `layoutLanes`.
List<(int lane, int lanes)> layoutColumns(List<CalItem> timed) {
  final out = List<(int, int)>.filled(timed.length, (0, 1));
  var from = 0, laneEnds = <int>[];
  void close(int to) {
    for (var i = from; i < to; i++) {
      out[i] = (out[i].$1, laneEnds.length);
    }
  }

  for (var i = 0; i < timed.length; i++) {
    final s = timed[i].start!, e = timed[i].end!;
    if (laneEnds.isNotEmpty && laneEnds.every((x) => x <= s)) {
      close(i);
      from = i;
      laneEnds = [];
    }
    var lane = laneEnds.indexWhere((x) => x <= s);
    if (lane < 0) {
      lane = laneEnds.length;
      laneEnds.add(e);
    } else {
      laneEnds[lane] = e;
    }
    out[i] = (lane, 1);
  }
  close(timed.length);
  return out;
}

/// The teaching day: [open] to [close], minutes since midnight.
class CalGrid {
  const CalGrid({this.open = 8 * 60, this.close = 18 * 60});
  final int open, close;
}

/// A timed class or eval that takes time (a zero-length one does not).
bool _busy(CalItem i) =>
    (i.kind == CalKind.cls || i.kind == CalKind.eval) &&
    i.start != null &&
    i.end != null &&
    clampDay(i).end! > clampDay(i).start!;

/// The gaps in [grid] on [day] that no timed class or eval covers.
List<(int start, int end)> freeSlots(
  List<CalItem> items,
  String day,
  CalGrid grid,
) {
  if (grid.open >= grid.close) return [];
  final busy = [
    for (final i in onDay(items, day))
      if (_busy(i)) clampDay(i),
  ]..sort((a, b) => a.start!.compareTo(b.start!));
  final out = <(int, int)>[];
  var at = grid.open;
  for (final b in busy) {
    if (b.start! > at) {
      out.add((at, b.start! < grid.close ? b.start! : grid.close));
    }
    if (b.end! > at) at = b.end!;
    if (at >= grid.close) break;
  }
  if (at < grid.close) out.add((at, grid.close));
  return out;
}

/// The timed class or eval items that overlap [candidate] on its day
/// (touching ends do not clash). [candidate] is one concrete day: a repeating
/// section is checked once per date by the caller.
List<CalItem> clashes(CalItem candidate, List<CalItem> items) {
  if (!_busy(candidate)) return const [];
  final c = clampDay(candidate);
  return [
    for (final i in onDay(items, c.date))
      if (_busy(i) &&
          i.id != c.id &&
          clampDay(i).start! < c.end! &&
          c.start! < clampDay(i).end!)
        i,
  ];
}

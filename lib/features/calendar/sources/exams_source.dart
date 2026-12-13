import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/features/calendar/sources/page_source.dart';

/// Everything evaluative: the published midsem and compre, and the dated parts
/// of Marks (timed when the student gave a time). [items] is what the Week
/// draws (today's [expandOccurrences] exams plus [marksInSpan]); [entries] is
/// what the Month lists (today's [evalEntries]). The payload is the
/// [Occurrence] or [CalendarEntry].
class ExamsSource extends PageSource {
  ExamsSource(
    super.tt,
    super.state, [
    super.load,
    List<CalendarEntry> Function()? marks,
  ]) : _marks = marks ?? (() => calendarEntries(allEvaluatives()));
  final List<CalendarEntry> Function() _marks;

  @override
  String get id => 'exams';

  /// The Month's evals, every date.
  List<CalendarEntry> entries() {
    final all = _marks();
    return evalEntries(tt(), state(), all, examDates(all));
  }

  /// The item id of a Month entry: a published exam (it has a time) is
  /// `ev:<course>|mid|compre` as in [items]; a Marks part is its markKey.
  static String itemIdOf(CalendarEntry e) =>
      e.time != null
          ? 'ev:${e.courseId}|${e.label == 'Midsem' ? 'mid' : 'compre'}'
          : 'ev:${markKey(e.courseId, e.label, dayStr(e.date))}';

  @override
  List<CalItem> items(CalQuery q) {
    final t = tt(), s = state(), all = _marks();
    final occs = expandOccurrences(
      t,
      s,
      from: q.from,
      to: q.to,
      examDates: examDates(all),
    );
    final m = marksInSpan(t, s, all, occs, from: q.from, to: q.to);
    CalItem timed(Occurrence o) => CalItem(
      id: switch (o.kind) {
        OccKind.midsem => 'ev:${o.courseId}|mid',
        OccKind.compre => 'ev:${o.courseId}|compre',
        _ => 'ev:${o.id.substring('mark|'.length)}',
      },
      kind: CalKind.eval,
      courseId: o.courseId,
      title: o.title,
      date: o.date,
      start: o.start,
      end: o.end,
      payload: o,
    );
    return [
      for (final o in occs)
        if (o.kind == OccKind.midsem || o.kind == OccKind.compre) timed(o),
      for (final o in m.timed) timed(o),
      for (final e in m.allDay)
        CalItem(
          id: 'ev:${markKey(e.courseId, e.label, dayStr(e.date))}',
          kind: CalKind.eval,
          courseId: e.courseId,
          title: e.label,
          date: dayStr(e.date),
          payload: e,
        ),
    ];
  }

  /// The Month's dot: a day with an eval.
  @override
  CalMark? mark(String date) =>
      entries().any((e) => dayStr(e.date) == date)
          ? const CalMark('dot')
          : null;

  @override
  List<CalRowData> rows(CalQuery q) => rowsFor(entries(), q);

  /// [rows] over [all], an [entries] the caller already has.
  List<CalRowData> rowsFor(List<CalendarEntry> all, CalQuery q) => [
    for (final (i, e) in all.indexed)
      if (dayStr(e.date).compareTo(q.from) >= 0 &&
          dayStr(e.date).compareTo(q.to) <= 0)
        CalRowData(label: e.label, sort: i, itemId: itemIdOf(e)),
  ];
}

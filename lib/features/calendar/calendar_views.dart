import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/core/calendar/filter.dart';
import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/query.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/features/calendar/sources/campus_source.dart';
import 'package:cgpa_calculator/features/calendar/sources/exams_source.dart';
import 'package:cgpa_calculator/shared/calendar/week_view.dart' show AllDayItem;

/// One line of Month's Next up: an eval ([entry]) or a campus date ([event]),
/// placed by [date] (an event already running sits on today), then [sort]
/// (campus dates first within a day).
class NextUpRow {
  const NextUpRow(this.date, this.sort, {this.entry, this.event});
  final String date;
  final int sort;
  final CalendarEntry? entry;
  final AcademicEvent? event;
}

/// Month's list: the evals and campus dates of [sel], or from [today] on.
/// `evals` and `events` say which of the two the Show chips let through.
/// [entries] is `exams.entries()` when the caller already has it.
List<NextUpRow> nextUp({
  required ExamsSource exams,
  required CampusSource campus,
  required String today,
  String? sel,
  bool evals = true,
  bool events = true,
  List<CalendarEntry>? entries,
}) {
  final q = CalQuery(from: sel ?? today, to: sel ?? '9999-12-31', today: today);
  final out = <NextUpRow>[];
  if (evals) {
    final all = entries ?? exams.entries();
    final shown = [
      for (final e in all)
        if (dayStr(e.date).compareTo(q.from) >= 0 &&
            dayStr(e.date).compareTo(q.to) <= 0)
          e,
    ];
    final rows = exams.rowsFor(all, q);
    for (final (i, e) in shown.indexed) {
      out.add(NextUpRow(dayStr(e.date), rows[i].sort, entry: e));
    }
  }
  if (events) {
    final items = campus.items(q), rows = campus.rows(q);
    for (final (i, it) in items.indexed) {
      out.add(
        NextUpRow(
          sel ?? (it.date.compareTo(today) < 0 ? today : it.date),
          rows[i].sort,
          event: it.payload as AcademicEvent,
        ),
      );
    }
  }
  return out..sort((a, b) {
    final d = a.date.compareTo(b.date);
    return d != 0 ? d : a.sort.compareTo(b.sort);
  });
}

/// What Week and Day draw for a span of days.
class WeekData {
  const WeekData(this.timed, this.allDay);
  final List<Occurrence> timed;
  final Map<String, List<AllDayItem>> allDay;
}

/// Timed blocks come from the timetable, the student's own entries and the
/// exams; all-day lines per date are holidays, then Marks dates, then campus
/// events. `academic` is the "show campus dates" switch; `live` is false when
/// the student's semester is not the published one (no campus events then).
WeekData weekData({
  required List<CalendarSource> timed,
  required ExamsSource exams,
  required CampusSource campus,
  required String from,
  required String to,
  required String today,
  required bool academic,
  required bool live,
  CalFilter filter = CalFilter.all,
}) {
  final q = CalQuery(from: from, to: to, today: today, filter: filter);
  final ex = applyFilter(exams.items(q), filter);
  final blocks = <Occurrence>[
    for (final i in [...expand(timed, q), ...ex])
      if (i.payload is Occurrence) i.payload as Occurrence,
  ]..sort((a, b) {
    final d = a.date.compareTo(b.date);
    if (d != 0) return d;
    return a.start != b.start
        ? a.start.compareTo(b.start)
        : a.id.compareTo(b.id);
  });
  final camp = academic ? applyFilter(campus.items(q), filter) : <CalItem>[];
  bool holiday(CalItem i) => (i.payload as AcademicEvent).kind == 'holiday';
  final allDay = <String, List<AllDayItem>>{};
  void put(String d, AllDayItem i) => (allDay[d] ??= []).add(i);
  for (var d = from; d.compareTo(to) <= 0; d = addDays(d, 1)) {
    for (final i in onDay(camp, d)) {
      if (holiday(i)) put(d, AllDayItem(i.title, 'holiday'));
    }
    for (final i in onDay(ex, d)) {
      if (i.payload case final CalendarEntry e) {
        put(
          d,
          AllDayItem(
            '${e.courseId} · ${e.label}',
            'eval',
            courseId: e.courseId,
            part: e.label,
          ),
        );
      }
    }
    if (live) {
      for (final i in onDay(camp, d)) {
        if (!holiday(i)) put(d, AllDayItem(i.title, 'event'));
      }
    }
  }
  return WeekData(blocks, allDay);
}

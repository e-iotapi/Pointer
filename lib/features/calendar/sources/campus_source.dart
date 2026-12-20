import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/sources/page_source.dart';

/// The campus's academic calendar: each [AcademicEvent] (holidays included)
/// as an all-day `event` item, multi-day through `endDate`. The payload is the
/// [AcademicEvent].
class CampusSource extends PageSource {
  CampusSource(super.tt, super.state, [super.load]);

  @override
  String get id => 'campus';

  List<AcademicEvent> get _events => tt()?.events ?? const [];

  /// Same key the page uses for an open row.
  static String idOf(AcademicEvent e) => 'camp:${e.from}|${e.title}';

  CalItem _item(AcademicEvent e) => CalItem(
    id: idOf(e),
    kind: CalKind.event,
    title: e.title,
    date: e.from,
    endDate: e.to,
    payload: e,
  );

  @override
  List<CalItem> items(CalQuery q) => [
    for (final e in _events)
      if (e.last.compareTo(q.from) >= 0 && e.from.compareTo(q.to) <= 0)
        _item(e),
  ];

  /// Today's `dotted` loop: every day an event covers has a dot.
  @override
  CalMark? mark(String date) =>
      _events.any(
            (e) => e.from.compareTo(date) <= 0 && e.last.compareTo(date) >= 0,
          )
          ? const CalMark('dot')
          : null;

  /// The Next-up lines: events that end on or after `q.from` and start by
  /// `q.to`. A selected day is `from == to`; no selection is `from = today`
  /// and a far `to`. They sort before the evals of their day (`i - 100000`,
  /// as the page does).
  @override
  List<CalRowData> rows(CalQuery q) => [
    for (final (i, e) in items(q).indexed)
      CalRowData(label: e.title, sort: i - 100000, itemId: e.id),
  ];
}

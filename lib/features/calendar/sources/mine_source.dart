import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/features/calendar/sources/page_source.dart';

/// What the student typed in: a `CalendarCustom` (an event of their own, or the
/// weekly times of a course the timetable lacks), via today's
/// [expandOccurrences]. Payload is the [Occurrence]. A Marks part the student
/// gave a time stays in `ExamsSource` (it comes from `marksInSpan`).
class MineSource extends PageSource {
  MineSource(super.tt, super.state, [super.load]);

  @override
  String get id => 'mine';

  @override
  List<CalItem> items(CalQuery q) {
    final s = state();
    return [
      for (final o in expandOccurrences(tt(), s, from: q.from, to: q.to))
        if (o.kind == OccKind.custom)
          _item(
            o,
            s.custom.firstWhere((c) => o.id.startsWith('custom|${c.id}|')),
          ),
    ];
  }

  CalItem _item(Occurrence o, CalendarCustom c) => CalItem(
    // One id per day of a repeat: `my:<custom.id>|<date>`.
    id: 'my:${c.id}|${o.date}',
    kind: c.course.isEmpty ? CalKind.event : CalKind.cls,
    courseId: c.course.isEmpty ? null : c.course,
    title: o.title,
    date: o.date,
    start: o.start,
    end: o.end,
    repeat: c.once ? null : CalRepeat(isoWeekday: c.d, until: c.until),
    payload: o,
  );
}

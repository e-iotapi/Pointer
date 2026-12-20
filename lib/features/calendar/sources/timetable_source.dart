import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/sources/page_source.dart';

/// The student's weekly classes: today's [expandOccurrences], the `cls` ones.
/// Each item's payload is its [Occurrence].
class TimetableSource extends PageSource {
  TimetableSource(super.tt, super.state, [super.load]);

  @override
  String get id => 'timetable';

  @override
  List<CalItem> items(CalQuery q) {
    final t = tt(), s = state();
    return [
      for (final o in expandOccurrences(t, s, from: q.from, to: q.to))
        if (o.kind == OccKind.cls)
          CalItem(
            id: 'tt:${o.id}',
            kind: CalKind.cls,
            courseId: o.courseId,
            title: o.title,
            date: o.date,
            start: o.start,
            end: o.end,
            // A class is `<slotId>|<date>`; the repeat is its slot, weekly.
            repeat: CalRepeat(
              isoWeekday: parseDate(o.date).weekday,
              until: s.repeatUntil[o.courseId] ?? t!.lastClassworkDay(),
              exceptions: {
                for (final r in s.removed)
                  if (r.startsWith('${_slot(o.id)}|'))
                    r.substring(_slot(o.id).length + 1),
              },
            ),
            payload: o,
          ),
    ];
  }

  static String _slot(String occId) =>
      occId.substring(0, occId.lastIndexOf('|'));
}

import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/shared/calendar/week_view.dart' show AllDayItem;
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:flutter/material.dart';

/// The all-day lines of [date]. [exams] are the student's own midsem, compre
/// and Marks-time blocks that day, listed under the campus-wide exam event.
/// Pops the tapped course id (String), [AllDayItem] (a Marks date) or
/// [Occurrence]; null when dismissed.
Future<Object?> showDaySheet(
  BuildContext context,
  String date,
  List<AllDayItem> items,
  List<Occurrence> exams,
) {
  return showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    builder:
        (_) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, Space.md, 20, Space.lg),
            children: [
              Text(
                dateLabel(date),
                style: TypeScale.sheetTitle.copyWith(
                  color: AppPalette.of(context).text,
                ),
              ),
              const SizedBox(height: Space.sm),
              for (final i in items) ...[
                CardRow(
                  title: i.label,
                  titleLines: 4,
                  subtitle: switch (i.kind) {
                    'holiday' => 'Holiday',
                    'eval' => 'Added by you',
                    _ => 'Academic calendar · campus-wide',
                  },
                  onTap:
                      i.kind == 'eval'
                          ? () => Navigator.pop(context, i)
                          : i.courseId == null
                          ? null
                          : () => Navigator.pop(context, i.courseId),
                ),
                if (i.kind == 'event' && i.label.toLowerCase().contains('exam'))
                  for (final o in exams)
                    CardRow(
                      title:
                          '${o.courseId} · ${o.kind == OccKind.mark
                              ? o.title
                              : o.kind == OccKind.compre
                              ? 'Compre'
                              : 'Midsem'}',
                      titleLines: 2,
                      subtitle: 'Your time · ${span(o.start, o.end)}',
                      onTap: () => Navigator.pop(context, o),
                    ),
              ],
            ],
          ),
        ),
  );
}

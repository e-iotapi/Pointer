import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/calendar/month_grid.dart'
    show calendarMonths;
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';

/// Board FlS_Calendar: an academic-calendar date in Next up. [open] shows the
/// whole title.
class CampusRow extends StatelessWidget {
  const CampusRow({
    super.key,
    required this.from,
    required this.title,
    required this.campus,
    required this.open,
    required this.onTap,
  });

  /// `YYYY-MM-DD`.
  final String from;
  final String title;
  final String campus;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final d = DateTime.parse(from);
    return AppCard(
      onTap: onTap,
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                Text(
                  '${d.day}',
                  style: TypeScale.section.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                Text(
                  calendarMonths[d.month - 1].substring(0, 3).toUpperCase(),
                  style: TypeScale.label.copyWith(
                    fontSize: 8,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: p.divider,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: open ? null : 1,
                  overflow: open ? null : TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Academic calendar'
                  '${campus.isEmpty ? '' : ' · ${campus[0].toUpperCase()}${campus.substring(1)}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.caption.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Container(
            height: 22,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: p.chipFill,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              'CAMPUS',
              style: TypeScale.label.copyWith(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: p.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One dated eval in Next up. [soon] ("Today", "3 days") replaces [trailing]
/// when set; [sub] is the line under the label.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    required this.date,
    required this.label,
    required this.sub,
    required this.soon,
    required this.trailing,
    required this.first,
    required this.onTap,
  });

  final DateTime date;
  final String label;
  final String sub;
  final String? soon;
  final String trailing;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final tone = p.gradeTone('C');
    final soon = this.soon;
    return AppCard(
      onTap: onTap,
      radius: Radii.row - 2,
      border: first ? BorderSide(color: p.border, width: 1.5) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Column(
              children: [
                Text(
                  '${date.day}',
                  style: TypeScale.section.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                Text(
                  calendarMonths[date.month - 1].substring(0, 3).toUpperCase(),
                  style: TypeScale.label.copyWith(
                    fontSize: 9,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: p.divider,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TypeScale.caption.copyWith(
                    fontSize: 10.5,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          if (soon != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: tone.fill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                soon,
                style: TypeScale.label.copyWith(
                  fontSize: 9.5,
                  color: tone.text,
                ),
              ),
            )
          else
            Text(
              trailing,
              style: TypeScale.caption.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: p.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

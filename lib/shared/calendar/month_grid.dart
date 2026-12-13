import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';

const calendarMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The month grid: [dated] days get a dot, [next] (the soonest eval) is ringed
/// while nothing is [selected]. Taps go to [onSelect].
class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.today,
    required this.selected,
    required this.next,
    required this.dated,
    required this.onSelect,
  });

  /// First day of the month shown.
  final DateTime month;
  final DateTime today;
  final DateTime? selected;
  final DateTime? next;
  final Set<DateTime> dated;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final first = month;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first
    final today = DateTime(this.today.year, this.today.month, this.today.day);
    final label = TypeScale.label.copyWith(fontSize: 9.5, color: p.textMuted);

    Widget cell(int day) {
      final d = DateTime(first.year, first.month, day);
      final past = d.isBefore(today);
      final isToday = d == today;
      final marked = selected == d || (selected == null && next == d);
      final has = dated.contains(d);
      final fg =
          isToday
              ? p.onInverse
              : marked
              ? p.onHero
              // Board `Calendar`: days gone by fade back.
              : past
              ? p.navIcon
              : p.icon;
      return Semantics(
        button: true,
        selected: selected == d,
        label:
            '$day ${calendarMonths[first.month - 1]}'
            '${has ? ', has dated work' : ''}${isToday ? ', today' : ''}',
        excludeSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => onSelect(d),
          child: SizedBox(
            height: 38,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      isToday
                          ? p.inverse
                          : marked
                          ? p.hero
                          : null,
                ),
                // Scales down rather than overflowing at large text sizes.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$day',
                        style: TypeScale.body.copyWith(
                          fontSize: 12.5,
                          fontWeight:
                              isToday || marked || has
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      if (has && !isToday && !marked)
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: past ? p.navIcon : p.text,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final cells = [
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++) cell(d),
    ];
    return AppCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Text(d, textAlign: TextAlign.center, style: label),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var r = 0; r < cells.length; r += 7)
            Row(
              children: [
                for (var c = r; c < r + 7; c++)
                  Expanded(
                    child: c < cells.length ? cells[c] : const SizedBox(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

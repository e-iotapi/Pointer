import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// The Month / Week / Day track (board FlS_Calendar): 44 tall, ink selected.
/// Not SegmentedTrack: that one is 40 tall on `mutedTone.fill` with no gap
/// and different type weights, so it would change pixels.
class CalendarTabs<T> extends StatelessWidget {
  const CalendarTabs({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String)> tabs;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.chipFill,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        spacing: 2,
        children: [
          for (final (v, label) in tabs)
            Expanded(
              child: Semantics(
                selected: v == value,
                button: true,
                child: Material(
                  color: v == value ? p.inverse : Colors.transparent,
                  borderRadius: BorderRadius.circular(19),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(19),
                    onTap: () => onChanged(v),
                    child: Center(
                      child: Text(
                        label,
                        style: TypeScale.body.copyWith(
                          fontSize: 12.5,
                          fontWeight:
                              v == value ? FontWeight.w700 : FontWeight.w600,
                          color: v == value ? p.onInverse : p.icon,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

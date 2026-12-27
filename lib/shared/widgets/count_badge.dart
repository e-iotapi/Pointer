import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'count_badge.style.g.dart';

/// The colouring of a count badge.
enum CountTone { waiting, on, neutral }

/// A small count or state pill (T3.7): "3 pending", "ON", "12".
class CountBadge extends StatelessWidget {
  const CountBadge(
    this.text, {
    super.key,
    this.tone = CountTone.waiting,
    this.small = false,
  });
  final String text;
  final CountTone tone;

  /// A tag beside a title ("NEW") rather than a count of its own.
  final bool small;

  /// "NEW" on a feature, small, until [until] (local time) or until the person
  /// has opened it ([seen]), whichever comes first; then null, so tags do not
  /// pile up.
  static CountBadge? newUntil(
    DateTime until, {
    bool seen = false,
    DateTime? now,
  }) =>
      seen || !(now ?? DateTime.now()).isBefore(until)
          ? null
          : const CountBadge('NEW', tone: CountTone.on, small: true);

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: CountBadgeStyle.height(small),
      padding: CountBadgeStyle.padding(small),
      decoration: BoxDecoration(
        color: CountBadgeStyle.fill(p, tone),
        borderRadius: BorderRadius.circular(CountBadgeStyle.radius(small)),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: CountBadgeStyle.label(
            AppStyle.of(context),
            small,
          ).copyWith(color: CountBadgeStyle.ink(p, tone)),
        ),
      ),
    );
  }
}

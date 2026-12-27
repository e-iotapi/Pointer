import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'stat_card.style.g.dart';

/// A labelled headline number, e.g. SGPA 9.17 · 24 credits.
///
/// [hero] fills it with the accent; use it for at most one card per screen.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.hero = false,
    this.onTap,
    this.tapHint,
  });

  final String label;
  final String value;
  final String? caption;
  final bool hero;

  /// Makes the card a button; the label gets a chevron.
  final VoidCallback? onTap;

  /// What tapping does, for screen readers ("Change profile").
  final String? tapHint;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final s = AppStyle.of(context);
    final fg = StatCardStyle.ink(p, hero);
    final muted = StatCardStyle.mutedInk(p, hero);
    final labelText = Text(
      label.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: StatCardStyle.label(s).copyWith(color: muted),
    );
    final body = Padding(
      padding: StatCardStyle.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onTap == null)
            labelText
          else
            Row(
              children: [
                Flexible(child: labelText),
                Icon(
                  Icons.expand_more_rounded,
                  size: StatCardStyle.labelIconSize,
                  color: muted,
                ),
              ],
            ),
          const SizedBox(height: StatCardStyle.valueGap),
          // Shrinks rather than clipping when the card is very narrow.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              // Dark mode sets the number a weight heavier (`DarkMain`).
              style: StatCardStyle.value(s, p.isDark).copyWith(color: fg),
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: StatCardStyle.captionGap),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: StatCardStyle.caption(s).copyWith(color: muted),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      hint: tapHint,
      child: Material(
        color: StatCardStyle.fill(p, hero),
        borderRadius: BorderRadius.circular(StatCardStyle.radius(s)),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? body : InkWell(onTap: onTap, child: body),
      ),
    );
  }
}

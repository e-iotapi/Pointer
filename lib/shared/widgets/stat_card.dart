import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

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
    final fg = hero ? p.onHero : p.text;
    final muted = hero ? p.onHeroMuted : p.textMuted;
    final labelText = Text(
      label.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppStyle.of(context).text.label.copyWith(color: muted),
    );
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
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
                Icon(Icons.expand_more_rounded, size: 16, color: muted),
              ],
            ),
          const SizedBox(height: 1),
          // Shrinks rather than clipping when the card is very narrow.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              // Dark mode sets the number a weight heavier (`DarkMain`).
              style: AppStyle.of(context).text.display.copyWith(
                color: fg,
                fontWeight: p.isDark ? FontWeight.w800 : FontWeight.w700,
              ),
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 1),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppStyle.of(context).text.caption.copyWith(color: muted),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      hint: tapHint,
      child: Material(
        color: hero ? p.hero : p.surface,
        borderRadius: BorderRadius.circular(AppStyle.of(context).shape.card),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? body : InkWell(onTap: onTap, child: body),
      ),
    );
  }
}

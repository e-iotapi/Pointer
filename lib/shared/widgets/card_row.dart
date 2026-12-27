import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

part 'card_row.style.g.dart';

/// A hairline between rows in a card, inset 13 (§3.13 `.hr`).
class CardDivider extends StatelessWidget {
  const CardDivider({super.key});

  @override
  Widget build(BuildContext context) => Divider(
    height: CardRowStyle.dividerHeight,
    indent: CardRowStyle.dividerInset,
    endIndent: CardRowStyle.dividerInset,
    color: CardRowStyle.dividerColor(AppPalette.of(context)),
  );
}

/// A list row inside a card (`.row`, §3.13): a leading badge or icon, a
/// title, an optional subtitle, and a trailing value or chevron.
class CardRow extends StatelessWidget {
  const CardRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.minHeight = CardRowStyle.minHeight,
    this.titleLines = 1,
    this.titleBadge,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double minHeight;

  /// How many lines the title may take before it ellipsizes.
  final int titleLines;

  /// A small badge drawn right after the title (the board's NEW).
  final Widget? titleBadge;

  @override
  Widget build(BuildContext context) {
    final s = AppStyle.of(context);
    final muted = CardRowStyle.mutedInk(AppPalette.of(context));
    final titleText = Text(
      title,
      maxLines: titleLines,
      overflow: TextOverflow.ellipsis,
      style: CardRowStyle.title(s),
    );
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: CardRowStyle.padding,
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: CardRowStyle.leadingGap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (titleBadge == null)
                    titleText
                  else
                    Row(
                      children: [
                        Flexible(child: titleText),
                        const SizedBox(width: CardRowStyle.badgeGap),
                        titleBadge!,
                      ],
                    ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: CardRowStyle.subtitle(s).copyWith(color: muted),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: CardRowStyle.trailingGap),
              trailing!,
            ] else if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: muted),
          ],
        ),
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

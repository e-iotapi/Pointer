import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'tier_tag.style.g.dart';

/// OWNER, ADMIN, PRESIDENT, CR.
class TierTag extends StatelessWidget {
  const TierTag(
    this.text, {
    super.key,
    this.strong = false,
    this.plain = false,
  });
  final String text;

  /// The grey tag a custom role wears (board `Rl_People`).
  final bool plain;

  /// Dark ground: owners and admins, and CRs on the boards.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: TierTagStyle.height,
      padding: TierTagStyle.padding,
      decoration: BoxDecoration(
        color:
            plain
                ? TierTagStyle.plainFill(p)
                : strong
                ? TierTagStyle.strongFill(p)
                : TierTagStyle.fill(p),
        borderRadius: BorderRadius.circular(TierTagStyle.radius),
      ),
      // On top, not a border: one size in both themes.
      foregroundDecoration:
          strong && p.isDark
              ? BoxDecoration(
                borderRadius: BorderRadius.circular(TierTagStyle.radius),
                border: Border.all(color: TierTagStyle.darkStroke(p)),
              )
              : null,
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: TierTagStyle.label(AppStyle.of(context)).copyWith(
            color:
                plain
                    ? TierTagStyle.plainInk(p)
                    : strong
                    ? TierTagStyle.strongInk(p)
                    : TierTagStyle.ink(p),
          ),
        ),
      ),
    );
  }
}

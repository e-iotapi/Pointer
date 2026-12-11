import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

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
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color:
            plain
                ? p.surfaceSunken
                : strong
                ? p.navBackground
                : p.hero,
        borderRadius: BorderRadius.circular(11),
      ),
      // On top, not a border: one size in both themes.
      foregroundDecoration:
          strong && p.isDark
              ? BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.divider),
              )
              : null,
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: AppStyle.of(context).text.caption.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.3,
            color:
                plain
                    ? p.text
                    : strong
                    ? p.hero
                    : p.onHero,
          ),
        ),
      ),
    );
  }
}

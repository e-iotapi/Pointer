import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'scope_chip.style.g.dart';

/// A campus or scope pill; [muted] for the second, grey one.
class ScopeChip extends StatelessWidget {
  const ScopeChip(
    this.text, {
    super.key,
    this.muted = false,
    this.icon,
    this.height = ScopeChipStyle.height,
  });
  final String text;
  final bool muted;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      height: height,
      padding: ScopeChipStyle.padding,
      decoration: BoxDecoration(
        color: ScopeChipStyle.fill(p, muted),
        borderRadius: BorderRadius.circular(ScopeChipStyle.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: ScopeChipStyle.iconSize,
              color: ScopeChipStyle.ink(p, muted),
            ),
            const SizedBox(width: ScopeChipStyle.iconGap),
          ],
          Text(
            text,
            style: ScopeChipStyle.label(
              AppStyle.of(context),
            ).copyWith(color: ScopeChipStyle.ink(p, muted)),
          ),
        ],
      ),
    );
  }
}

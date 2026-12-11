import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

/// A campus or scope pill; [muted] for the second, grey one.
class ScopeChip extends StatelessWidget {
  const ScopeChip(
    this.text, {
    super.key,
    this.muted = false,
    this.icon,
    this.height = 26,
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
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: muted ? p.surfaceSunken : p.hero,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: muted ? p.text : p.onHero),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: AppStyle.of(context).text.caption.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: muted ? p.text : p.onHero,
            ),
          ),
        ],
      ),
    );
  }
}

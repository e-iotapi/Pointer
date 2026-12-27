import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'outlined_pill.style.g.dart';

/// An outlined stadium button, 42 tall, 1.5 px ink border (§3.22).
class OutlinedPill extends StatelessWidget {
  const OutlinedPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.trailing,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final ink = OutlinedPillStyle.ink(AppPalette.of(context));
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(color: ink, width: OutlinedPillStyle.strokeWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Container(
            height: OutlinedPillStyle.height,
            padding: OutlinedPillStyle.padding,
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: OutlinedPillStyle.label(
                    AppStyle.of(context),
                  ).copyWith(color: ink),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: OutlinedPillStyle.iconGap),
                  Icon(trailing, size: OutlinedPillStyle.iconSize, color: ink),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:flutter/material.dart';

/// A 20 tall chip for a fact about a row: filled, or dashed for something
/// not there yet ("No scheme yet", "no avg").
class MiniChip extends StatelessWidget {
  const MiniChip(
    this.text, {
    super.key,
    this.fill,
    this.ink,
    this.dashed = false,
  });
  final String text;
  final Color? fill, ink;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final box = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 20),
      child: Center(
        widthFactor: 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            text,
            maxLines: 1,
            style: AppStyle.of(context).text.caption.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: ink ?? p.textMuted,
            ),
          ),
        ),
      ),
    );
    return dashed
        ? DashedOutline(color: p.textMuted, radius: 10, child: box)
        : DecoratedBox(
          decoration: BoxDecoration(
            color: fill ?? p.surfaceSunken,
            borderRadius: BorderRadius.circular(10),
          ),
          child: box,
        );
  }
}

import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:flutter/material.dart';

part 'mini_chip.style.g.dart';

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
      constraints: const BoxConstraints(minHeight: MiniChipStyle.minHeight),
      child: Center(
        widthFactor: 1,
        child: Padding(
          padding: MiniChipStyle.padding,
          child: Text(
            text,
            maxLines: 1,
            style: MiniChipStyle.label(
              AppStyle.of(context),
            ).copyWith(color: ink ?? MiniChipStyle.ink(p)),
          ),
        ),
      ),
    );
    return dashed
        ? DashedOutline(
          color: MiniChipStyle.stroke(p),
          radius: MiniChipStyle.radius,
          child: box,
        )
        : DecoratedBox(
          decoration: BoxDecoration(
            color: fill ?? MiniChipStyle.fill(p),
            borderRadius: BorderRadius.circular(MiniChipStyle.radius),
          ),
          child: box,
        );
  }
}

import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

part 'grade_chip.style.g.dart';

/// A letter grade in its tone. Never shrinks, so a long title beside it
/// ellipsizes instead of pushing it off screen.
class GradeChip extends StatelessWidget {
  const GradeChip(this.grade, {super.key, this.muted = false});

  /// The letter as shown ("A-", "NC", "GD"…).
  final String grade;

  /// Greys the chip out for a course that does not count.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final s = AppStyle.of(context);
    final tone = muted ? p.mutedTone : p.gradeTone(grade);
    return Container(
      constraints: const BoxConstraints(
        minWidth: GradeChipStyle.minWidth,
        minHeight: GradeChipStyle.minHeight,
      ),
      padding: GradeChipStyle.padding,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone.fill,
        borderRadius: BorderRadius.circular(GradeChipStyle.radius(s)),
      ),
      child: Text(
        grade,
        maxLines: 1,
        style: GradeChipStyle.label(s).copyWith(color: tone.text),
      ),
    );
  }
}

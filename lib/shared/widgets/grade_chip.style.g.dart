// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'grade_chip.dart';

abstract final class GradeChipStyle {
  static const double minWidth = Sizes.gradeChipMinWidth;
  static const double minHeight = Sizes.gradeChipHeight;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 8);
  static double radius(AppStyle s) => s.shape.chip;
  static TextStyle label(AppStyle s) => s.text.gradeChip;
}

// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'outlined_pill.dart';

abstract final class OutlinedPillStyle {
  static const double height = 42;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 16);
  static const double strokeWidth = 1.5;
  static const double iconGap = 6;
  static const double iconSize = 16;
  static Color ink(AppPalette p) => p.text;
  static TextStyle label(AppStyle s) =>
      s.text.body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700);
}

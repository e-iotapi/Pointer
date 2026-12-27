// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'mini_chip.dart';

abstract final class MiniChipStyle {
  static const double minHeight = 20;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 8);
  static const double radius = 10;
  static Color fill(AppPalette p) => p.surfaceSunken;
  static Color stroke(AppPalette p) => p.textMuted;
  static Color ink(AppPalette p) => p.textMuted;
  static TextStyle label(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 10.5, fontWeight: FontWeight.w700);
}

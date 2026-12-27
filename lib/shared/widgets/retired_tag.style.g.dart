// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'retired_tag.dart';

abstract final class RetiredTagStyle {
  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: 6,
    vertical: 1,
  );
  static double radius(AppStyle s) => s.shape.check;
  static Color fill(AppPalette p) => p.surfaceSunken;
  static Color stroke(AppPalette p) => p.outline;
  static TextStyle label(AppStyle s) => s.text.caption.copyWith(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
  );
  static Color ink(AppPalette p) => p.textMuted;
}

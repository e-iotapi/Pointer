// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'tier_tag.dart';

abstract final class TierTagStyle {
  static const double height = 22;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 9);
  static const double radius = 11;
  static Color fill(AppPalette p) => p.hero;
  static Color ink(AppPalette p) => p.onHero;
  static Color strongFill(AppPalette p) => p.navBackground;
  static Color strongInk(AppPalette p) => p.hero;
  static Color plainFill(AppPalette p) => p.surfaceSunken;
  static Color plainInk(AppPalette p) => p.text;
  static Color darkStroke(AppPalette p) => p.divider;
  static TextStyle label(AppStyle s) => s.text.caption.copyWith(
    fontSize: 10,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.3,
  );
}

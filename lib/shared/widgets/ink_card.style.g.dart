// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'ink_card.dart';

abstract final class InkCardStyle {
  static Color fill(AppPalette p) => p.navBackground;
  static Color darkStroke(AppPalette p) => p.hero;
  static TextStyle eyebrow(AppStyle s) =>
      s.text.label.copyWith(letterSpacing: 1.2);
  static Color eyebrowInk(AppPalette p) => p.hero;
  static const double eyebrowGap = 6;
  static TextStyle text(AppStyle s) => s.text.caption;
  static Color textInk(AppPalette p) => p.navIcon;
}

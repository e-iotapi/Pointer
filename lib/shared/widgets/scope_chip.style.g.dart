// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'scope_chip.dart';

abstract final class ScopeChipStyle {
  static const double height = 26;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 10);
  static const double radius = 13;
  static const double iconSize = 12;
  static const double iconGap = 5;
  static Color fill(AppPalette p, bool muted) => switch (muted) {
    true => p.surfaceSunken,
    false => p.hero,
  };
  static Color ink(AppPalette p, bool muted) => switch (muted) {
    true => p.text,
    false => p.onHero,
  };
  static TextStyle label(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w700);
}

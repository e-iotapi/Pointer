// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'count_pill.dart';

abstract final class CountPillStyle {
  static const double height = 38;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 14);
  static Color fill(AppPalette p, bool selected) => switch (selected) {
    true => p.hero,
    false => Colors.transparent,
  };
  static Color stroke(AppPalette p, bool selected) => switch (selected) {
    true => p.hero,
    false => p.outline,
  };
  static Color ink(AppPalette p, bool selected) => switch (selected) {
    true => p.onHero,
    false => p.text,
  };
  static TextStyle label(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700);
}

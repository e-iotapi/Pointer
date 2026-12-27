// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'stat_card.dart';

abstract final class StatCardStyle {
  static const EdgeInsets padding = EdgeInsets.only(
    left: 16,
    top: 16,
    right: 16,
    bottom: 14,
  );
  static double radius(AppStyle s) => s.shape.card;
  static const double labelIconSize = 16;
  static const double valueGap = 1;
  static const double captionGap = 1;
  static Color fill(AppPalette p, bool hero) => switch (hero) {
    true => p.hero,
    false => p.surface,
  };
  static Color ink(AppPalette p, bool hero) => switch (hero) {
    true => p.onHero,
    false => p.text,
  };
  static Color mutedInk(AppPalette p, bool hero) => switch (hero) {
    true => p.onHeroMuted,
    false => p.textMuted,
  };
  static TextStyle label(AppStyle s) => s.text.label;
  static TextStyle value(AppStyle s, bool isDark) => switch (isDark) {
    true => s.text.display.copyWith(fontWeight: FontWeight.w800),
    false => s.text.display.copyWith(fontWeight: FontWeight.w700),
  };
  static TextStyle caption(AppStyle s) => s.text.caption;
}

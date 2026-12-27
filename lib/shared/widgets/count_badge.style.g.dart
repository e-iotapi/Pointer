// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'count_badge.dart';

abstract final class CountBadgeStyle {
  static double height(bool small) => switch (small) {
    true => 16,
    false => 24,
  };
  static EdgeInsets padding(bool small) => switch (small) {
    true => const EdgeInsets.symmetric(horizontal: 6),
    false => const EdgeInsets.symmetric(horizontal: 10),
  };
  static double radius(bool small) => switch (small) {
    true => 8,
    false => 12,
  };
  static Color fill(AppPalette p, CountTone tone) => switch (tone) {
    CountTone.waiting => p.noticeTone.fill,
    CountTone.on => p.hero,
    CountTone.neutral => p.mutedTone.fill,
  };
  static Color ink(AppPalette p, CountTone tone) => switch (tone) {
    CountTone.waiting => p.noticeTone.text,
    CountTone.on => p.onHero,
    CountTone.neutral => p.mutedTone.text,
  };
  static TextStyle label(AppStyle s, bool small) => switch (small) {
    true => s.text.caption.copyWith(fontSize: 9, fontWeight: FontWeight.w800),
    false => s.text.caption.copyWith(
      fontSize: 10.5,
      fontWeight: FontWeight.w800,
    ),
  };
}

// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'code_badge.dart';

abstract final class CodeBadgeStyle {
  static const double width = 38;
  static const double height = 29;
  static const double radius = 9;
  static const double emptyStrokeWidth = 1;
  static Color emptyStroke(AppPalette p) => p.outline;
  static Color fill(AppPalette p, CodeTone tone) => switch (tone) {
    CodeTone.neutral => const Color(0xFFF0F0EA),
    CodeTone.first => p.hero,
    CodeTone.second => p.inverse,
    CodeTone.selected => p.inverse,
    CodeTone.empty => p.surface,
  };
  static Color ink(AppPalette p, CodeTone tone) => switch (tone) {
    CodeTone.neutral => const Color(0xFF45453C),
    CodeTone.first => p.onHero,
    CodeTone.second => p.hero,
    CodeTone.selected => p.onInverse,
    CodeTone.empty => p.text,
  };
  static TextStyle label(AppStyle s) =>
      s.text.body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w800);
}

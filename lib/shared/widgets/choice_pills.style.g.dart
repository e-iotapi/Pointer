// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'choice_pills.dart';

abstract final class ChoicePillsStyle {
  static TextStyle label(AppStyle s, bool on) => switch (on) {
    true => s.text.body.copyWith(fontWeight: FontWeight.w700),
    false => s.text.body.copyWith(fontWeight: FontWeight.w600),
  };
  static double fontSize(bool small) => switch (small) {
    true => 11.5,
    false => 12.5,
  };
  static Color fill(AppPalette p, bool on) => switch (on) {
    true => p.inverse,
    false => Colors.transparent,
  };
  static Color ink(AppPalette p, bool on) => switch (on) {
    true => p.onInverse,
    false => p.text,
  };
  static Color stroke(AppPalette p, bool small) => switch (small) {
    true => p.outline,
    false => p.border,
  };
  static const double minWidth = 44;
  static double minHeight(bool small) => switch (small) {
    true => 32,
    false => Sizes.pill,
  };
  static double padX(bool small) => switch (small) {
    true => 12,
    false => 14,
  };
  static const double equalPadX = 4;
  static const double padY = 5;
  static const double gap = 6;
}

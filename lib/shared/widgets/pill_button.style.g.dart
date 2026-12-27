// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'pill_button.dart';

abstract final class PillButtonStyle {
  static const double height = Sizes.pill;
  static const double iconOnlyHeight = Sizes.pillSmall;
  static const double paddingX = 15;
  static const double iconOnlySize = 15;
  static const double iconSize = 14;
  static const double iconGap = 6;
  static Color fill(AppPalette p, bool selected) => switch (selected) {
    true => p.inverse,
    false => Colors.transparent,
  };
  static Color ink(AppPalette p, bool selected) => switch (selected) {
    true => p.onInverse,
    false => p.icon,
  };
  static Color stroke(AppPalette p) => p.outline;
  static TextStyle label(AppStyle s, bool selected) => switch (selected) {
    true => s.text.button.copyWith(fontWeight: FontWeight.w700),
    false => s.text.button.copyWith(fontWeight: FontWeight.w500),
  };
}

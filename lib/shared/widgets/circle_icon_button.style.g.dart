// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'circle_icon_button.dart';

abstract final class CircleIconButtonStyle {
  static const double size = Sizes.iconButton;
  static const double iconSize = 20;
  static Color fill(AppPalette p, bool filled) => switch (filled) {
    true => p.accent,
    false => p.surface,
  };
  static Color ink(AppPalette p, bool filled) => switch (filled) {
    true => p.background,
    false => p.text,
  };
}

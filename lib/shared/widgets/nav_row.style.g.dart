// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'nav_row.dart';

abstract final class NavRowStyle {
  static const double tileSize = 32;
  static const double tileRadius = 11;
  static const double iconSize = 17;
  static Color fill(AppPalette p, bool accent) => switch (accent) {
    true => p.hero,
    false => p.surfaceSunken,
  };
  static Color ink(AppPalette p, bool accent) => switch (accent) {
    true => p.onHero,
    false => p.icon,
  };
}

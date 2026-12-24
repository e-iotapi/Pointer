// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'stars.dart';

abstract final class StarsStyle {
  static const double size = 16;
  static const double tapPadding = 4;
  static Color ink(AppPalette p, bool filled) => switch (filled) {
    true => p.accent,
    false => p.textMuted,
  };
}

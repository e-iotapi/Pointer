// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'select_row.dart';

abstract final class SelectRowStyle {
  static const double radius = 14;
  static const double minHeight = 44;
  static const EdgeInsets padding = EdgeInsets.only(
    left: 14,
    top: 10,
    right: 10,
    bottom: 10,
  );
  static Color fill(AppPalette p) => p.background;
  static Color stroke(AppPalette p) => p.outline;
  static TextStyle label(AppStyle s) =>
      s.text.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600);
  static Color ink(AppPalette p, bool placeholder) => switch (placeholder) {
    true => p.textMuted,
    false => p.text,
  };
  static Color chevronInk(AppPalette p) => p.textMuted;
}

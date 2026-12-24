// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'no_connection.dart';

abstract final class NoConnectionStyle {
  static const EdgeInsets padding = EdgeInsets.only(
    left: Space.xxl,
    top: Space.xxl,
    right: Space.xxl,
    bottom: Space.xxl,
  );
  static const double iconGap = Space.md;
  static const double titleGap = Space.xs;
  static const double buttonGap = Space.lg;
  static TextStyle title(AppStyle s) => s.text.body;
  static Color titleInk(AppPalette p) => p.text;
  static TextStyle body(AppStyle s) => s.text.caption;
  static Color bodyInk(AppPalette p) => p.textMuted;
}

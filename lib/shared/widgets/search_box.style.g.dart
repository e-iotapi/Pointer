// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'search_box.dart';

abstract final class SearchBoxStyle {
  static const double height = 46;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 14);
  static const double radius = 23;
  static Color fill(AppPalette p) => p.surface;
  static const double iconSize = 16;
  static const double gap = 8;
  static TextStyle input(AppStyle s) => s.text.body.copyWith(fontSize: 13);
  static Color ink(AppPalette p) => p.text;
  static TextStyle hint(AppStyle s) =>
      s.text.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500);
  static Color hintInk(AppPalette p) => p.textMuted;
}

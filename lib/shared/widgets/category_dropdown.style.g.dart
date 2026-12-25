// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'category_dropdown.dart';

abstract final class CategoryDropdownStyle {
  static const double height = 38;
  static const double radius = 13;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: Space.md);
  static const double gap = Space.xs;
  static const double iconSize = 16;
  static Color fill(AppPalette p) => p.surface;
  static Color stroke(AppPalette p) => p.border;
  static Color ink(AppPalette p) => p.text;
  static Color iconInk(AppPalette p) => p.textMuted;
  static TextStyle label(AppStyle s) =>
      s.text.caption.copyWith(fontWeight: FontWeight.w600);
  static const double sheetRadius = 28;
  static const double sheetMaxWidth = 640;
  static const EdgeInsets sheetPadding = EdgeInsets.only(top: 16, bottom: 16);
  static const EdgeInsets headingPadding = EdgeInsets.only(
    left: 20,
    right: 20,
    bottom: 6,
  );
  static TextStyle heading(AppStyle s) => s.text.label;
  static Color headingInk(AppPalette p) => p.textMuted;
  static const double rowHeight = 48;
}

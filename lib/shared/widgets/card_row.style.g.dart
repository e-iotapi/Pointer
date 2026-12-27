// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'card_row.dart';

abstract final class CardRowStyle {
  static const double dividerHeight = 1;
  static const double dividerInset = 13;
  static Color dividerColor(AppPalette p) => p.divider;
  static const double minHeight = 52;
  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: 15,
    vertical: 8,
  );
  static const double leadingGap = 10;
  static const double badgeGap = 6;
  static const double trailingGap = Space.sm;
  static TextStyle title(AppStyle s) =>
      s.text.body.copyWith(fontSize: 13, fontWeight: FontWeight.w700);
  static TextStyle subtitle(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 10.5);
  static Color mutedInk(AppPalette p) => p.textMuted;
}

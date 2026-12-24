// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'confirm_dialog.dart';

abstract final class ConfirmDialogStyle {
  static const double maxWidth = 400;
  static const double radius = 22;
  static const EdgeInsets padding = EdgeInsets.only(
    left: 20,
    top: 20,
    right: 20,
    bottom: 16,
  );
  static Color fill(AppPalette p) => p.surface;
  static TextStyle titleText(AppStyle s) => s.text.section;
  static Color titleInk(AppPalette p) => p.text;
  static TextStyle bodyText(AppStyle s) =>
      s.text.body.copyWith(fontWeight: FontWeight.w500);
  static Color bodyInk(AppPalette p) => p.textMuted;
  static const double bodyGap = Space.sm;
  static const double contentGap = Space.md;
  static const double actionsGap = Space.lg;
  static const double pillGap = 8;
  static const double pillMinHeight = Sizes.minTouch;
  static const EdgeInsets pillPadding = EdgeInsets.symmetric(
    horizontal: 10,
    vertical: 6,
  );
  static TextStyle pillLabel(AppStyle s) =>
      s.text.button.copyWith(fontSize: 13);
  static Color pillStroke(AppPalette p) => p.outline;
}

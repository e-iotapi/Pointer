// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'icon_dialog.dart';

abstract final class IconDialogStyle {
  static Color fill(AppPalette p) => p.background;
  static const double radius = 28;
  static const EdgeInsets insetPadding = EdgeInsets.symmetric(horizontal: 24);
  static const EdgeInsets padding = EdgeInsets.only(
    left: 20,
    top: 20,
    right: 20,
    bottom: 20,
  );
  static const double gap = 12;
  static const double tileSize = 44;
  static const double tileRadius = 15;
  static const double iconSize = 20;
  static TextStyle titleText(AppStyle s) =>
      s.text.title.copyWith(fontSize: 18, letterSpacing: -0.3);
  static TextStyle bodyText(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 12);
  static const double buttonGap = 4;
  static const double buttonHeight = 52;
  static TextStyle buttonLabel(AppStyle s) =>
      s.text.body.copyWith(fontSize: 14, fontWeight: FontWeight.w700);
}

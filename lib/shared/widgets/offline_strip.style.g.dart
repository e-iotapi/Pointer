// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'offline_strip.dart';

abstract final class OfflineStripStyle {
  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 10,
  );
  static const double radius = 22;
  static Color fill(AppPalette p) => p.surface;
  static Color stroke(AppPalette p) => p.outline;
  static const double iconTileSize = 30;
  static const double iconSize = 16;
  static const double gap = 11;
  static TextStyle title(AppStyle s) =>
      s.text.body.copyWith(fontSize: 12, fontWeight: FontWeight.w700);
  static Color titleInk(AppPalette p) => p.text;
  static TextStyle subtitle(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 10);
  static Color subtitleInk(AppPalette p) => p.textMuted;
}

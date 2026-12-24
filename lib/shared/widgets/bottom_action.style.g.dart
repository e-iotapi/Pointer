// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'bottom_action.dart';

abstract final class BottomActionStyle {
  static const double fade = 132;
  static const double barHeight = 76;
  static const double captionHeight = 20;
  static const EdgeInsets padding = EdgeInsets.only(
    left: Space.gutter,
    right: Space.gutter,
    bottom: Space.md,
  );
  static const double captionGap = 6;
  static TextStyle caption(AppStyle s) =>
      s.text.caption.copyWith(fontSize: 10.5);
  static Color captionInk(AppPalette p) => p.textMuted;
}

// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'amber_pill.dart';

abstract final class AmberPillStyle {
  static const double height = 34;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 15);
  static const double strokeWidth = 1.2;
  static Color ink(AppPalette p) => p.noticeTone.text;
  static TextStyle label(AppStyle s) =>
      s.text.body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700);
}

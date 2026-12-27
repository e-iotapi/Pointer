// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'page_header.dart';

abstract final class PageHeaderStyle {
  static const double buttonSize = 42;
  static const double leadingGap = 12;
  static const double actionGap = Space.sm;
  static const double titleGap = Space.md;
  static const double eyebrowGap = 1;
  static TextStyle eyebrow(AppStyle s) => s.text.label;
  static Color eyebrowInk(AppPalette p) => p.textMuted;
  static TextStyle title(AppStyle s, bool leading) => switch (leading) {
    true => s.text.title.copyWith(fontSize: 21, letterSpacing: -0.5),
    false => s.text.title.copyWith(fontSize: 22, letterSpacing: -0.7),
  };
  static Color titleInk(AppPalette p) => p.text;
  static const double bodyInset = 18;
}

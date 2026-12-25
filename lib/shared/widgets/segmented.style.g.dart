// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'segmented.dart';

abstract final class SegmentedStyle {
  static const double pairHeight = 44;
  static const double pairRadius = 14;
  static const double pairGap = 8;
  static Color stroke(AppPalette p) => p.outline;
  static TextStyle label(AppStyle s) =>
      s.text.body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700);
  static Color fill(AppPalette p, bool on) => switch (on) {
    true => p.inverse,
    false => Colors.transparent,
  };
  static Color pairInk(AppPalette p, bool on) => switch (on) {
    true => p.onInverse,
    false => p.text,
  };
  static const double trackHeight = 40;
  static const double trackInset = 3;
  static Color trackFill(AppPalette p) => p.mutedTone.fill;
  static Color trackInk(AppPalette p, bool on) => switch (on) {
    true => p.onInverse,
    false => p.textMuted,
  };
}

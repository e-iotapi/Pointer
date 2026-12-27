// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'tag_badge.dart';

abstract final class TagBadgeStyle {
  static const double height = 22;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 8);
  static const double radius = 11;
  static Color fill(AppPalette p, TagTone tone) => switch (tone) {
    TagTone.official => Color.lerp(p.surface, p.hero, 0.4)!,
    TagTone.yours => p.noticeTone.fill,
    TagTone.updated => p.hero,
    TagTone.fromParts => p.mutedTone.fill,
    TagTone.dropped => p.surfaceSunken,
    TagTone.confirm => p.inverse,
  };
  static Color ink(AppPalette p, TagTone tone) => switch (tone) {
    TagTone.official => p.isDark ? p.hero : const Color(0xFF1F5240),
    TagTone.yours => p.noticeTone.text,
    TagTone.updated => p.onHero,
    TagTone.fromParts => p.mutedTone.text,
    TagTone.dropped => p.textMuted,
    TagTone.confirm => p.onInverse,
  };
  static TextStyle label(AppStyle s) => s.text.caption.copyWith(
    fontSize: 10,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.3,
  );
}

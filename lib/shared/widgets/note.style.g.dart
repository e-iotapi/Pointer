// GENERATED from tools/figma/design/kit_styles.json by tools/figma/codegen_kit_styles.mjs — do not edit.
// Run `node tools/figma/codegen_kit_styles.mjs` to regenerate.
part of 'note.dart';

abstract final class NoteStyle {
  static const EdgeInsets padding = EdgeInsets.only(
    left: 4,
    top: Space.sm,
    right: 4,
  );
  static TextStyle text(AppStyle s) => s.text.caption.copyWith(fontSize: 11);
  static Color ink(AppPalette p) => p.textMuted;
}

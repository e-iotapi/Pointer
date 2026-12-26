// GENERATED from tools/figma/design/screens/sem_offshoot.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12037.

sealed class SemOffshootState {
  const SemOffshootState();
}

/// The offshoot score in the hero card: the total over the most there is. The card, progress bar, caption and the course lists stay in offshoot_panel.dart.
final class SemOffshootData extends SemOffshootState {
  const SemOffshootData({required this.total, required this.outOf});
  final String total;
  final String outOf;
}

class SemOffshootActions {
  const SemOffshootActions();
}

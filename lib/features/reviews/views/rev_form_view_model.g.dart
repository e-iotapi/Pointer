// GENERATED from tools/figma/design/screens/rev_form.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12167.

sealed class RevFormState {
  const RevFormState();
}

/// The review form header: course id and campus, and Your review or Edit your review. Stars, text and posting stay in review_form.dart.
final class RevFormData extends RevFormState {
  const RevFormData({required this.eyebrow, required this.title});
  final String eyebrow;
  final String title;
}

class RevFormActions {
  const RevFormActions();
}

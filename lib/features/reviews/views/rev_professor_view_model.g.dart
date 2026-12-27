// GENERATED from tools/figma/design/screens/rev_professor.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12139.

sealed class RevProfessorState {
  const RevProfessorState();
}

/// The professor Reviews header: department and campus, and the name. Courses taught and reviews stay in professor_reviews.dart.
final class RevProfessorData extends RevProfessorState {
  const RevProfessorData({required this.eyebrow, required this.title});
  final String eyebrow;
  final String title;
}

class RevProfessorActions {
  const RevProfessorActions();
}

// GENERATED from tools/figma/design/screens/res_course.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12212.

sealed class ResCourseState {
  const ResCourseState();
}

/// The course resources header: course id and title. Links and adding links stay in resource_course_page.dart.
final class ResCourseData extends ResCourseState {
  const ResCourseData({required this.eyebrow, required this.title});
  final String eyebrow;
  final String title;
}

class ResCourseActions {
  const ResCourseActions();
}

// GENERATED from tools/figma/design/screens/rev_course.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12125.

import 'package:flutter/widgets.dart';

sealed class RevCourseState {
  const RevCourseState();
}

/// The course Reviews header: course id and campus, the title, and the Resources button. Professor picker, reviews and the gate stay in course_reviews.dart.
final class RevCourseData extends RevCourseState {
  const RevCourseData({
    required this.eyebrow,
    required this.title,
    required this.actions,
  });
  final String eyebrow;
  final String title;
  final Widget actions;
}

class RevCourseActions {
  const RevCourseActions();
}

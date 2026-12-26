// GENERATED from tools/figma/design/screens/marks_course.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12056.

import 'package:flutter/widgets.dart';

sealed class MarksCourseState {
  const MarksCourseState();
}

/// The course Marks header: course id and credits, the title, and the Edit scheme and Delete course buttons. Evaluatives, totals and sheets stay in marks_page.dart.
final class MarksCourseData extends MarksCourseState {
  const MarksCourseData({
    required this.eyebrow,
    required this.title,
    required this.actions,
  });
  final String eyebrow;
  final String title;
  final Widget actions;
}

class MarksCourseActions {
  const MarksCourseActions();
}

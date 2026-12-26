// GENERATED from tools/figma/design/screens/marks_course.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12056.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'marks_course_view_model.g.dart';

class MarksCourseView extends StatelessWidget {
  const MarksCourseView({
    super.key,
    required this.state,
    required this.actions,
  });
  final MarksCourseState state;
  final MarksCourseActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final MarksCourseData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, MarksCourseData v) {
    return PageHeader(
      eyebrow: v.eyebrow,
      title: v.title,
      leading: false,
      actions: [v.actions],
    );
  }
}

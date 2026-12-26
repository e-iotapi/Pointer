// GENERATED from tools/figma/design/screens/rev_course.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12125.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'rev_course_view_model.g.dart';

class RevCourseView extends StatelessWidget {
  const RevCourseView({super.key, required this.state, required this.actions});
  final RevCourseState state;
  final RevCourseActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final RevCourseData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, RevCourseData v) {
    return PageHeader(eyebrow: v.eyebrow, title: v.title, actions: [v.actions]);
  }
}

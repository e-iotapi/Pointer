// GENERATED from tools/figma/design/screens/res_course.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12212.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'res_course_view_model.g.dart';

class ResCourseView extends StatelessWidget {
  const ResCourseView({super.key, required this.state, required this.actions});
  final ResCourseState state;
  final ResCourseActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ResCourseData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ResCourseData v) {
    return PageHeader(eyebrow: v.eyebrow, title: v.title);
  }
}

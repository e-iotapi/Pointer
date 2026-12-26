// GENERATED from tools/figma/design/screens/res_courses.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12198.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'res_courses_view_model.g.dart';

class ResCoursesView extends StatelessWidget {
  const ResCoursesView({super.key, required this.state, required this.actions});
  final ResCoursesState state;
  final ResCoursesActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ResCoursesData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ResCoursesData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Course resources');
  }
}

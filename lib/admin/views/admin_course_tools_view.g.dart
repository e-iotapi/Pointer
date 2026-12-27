// GENERATED from tools/figma/design/screens/m_admin_course_tools.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12398.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_course_tools_view_model.g.dart';

class AdminCourseToolsView extends StatelessWidget {
  const AdminCourseToolsView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminCourseToolsState state;
  final AdminCourseToolsActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminCourseToolsData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminCourseToolsData v) {
    return PageHeader(
      eyebrow: 'CONTROLS · COURSE TOOLS',
      title: 'Course tools',
    );
  }
}

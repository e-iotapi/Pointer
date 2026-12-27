// GENERATED from tools/figma/design/screens/m_admin_timetable.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12384.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_timetable_view_model.g.dart';

class AdminTimetableView extends StatelessWidget {
  const AdminTimetableView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminTimetableState state;
  final AdminTimetableActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminTimetableData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminTimetableData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Timetable');
  }
}

// GENERATED from tools/figma/design/screens/m_admin_roster.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12356.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_roster_view_model.g.dart';

class AdminRosterView extends StatelessWidget {
  const AdminRosterView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminRosterState state;
  final AdminRosterActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminRosterData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminRosterData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Roster');
  }
}

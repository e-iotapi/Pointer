// GENERATED from tools/figma/design/screens/m_admin_approvals.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12328.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_approvals_view_model.g.dart';

class AdminApprovalsView extends StatelessWidget {
  const AdminApprovalsView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminApprovalsState state;
  final AdminApprovalsActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminApprovalsData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminApprovalsData v) {
    return PageHeader(eyebrow: 'CONTROLS · TOOLS', title: 'Contributors');
  }
}

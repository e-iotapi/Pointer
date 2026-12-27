// GENERATED from tools/figma/design/screens/m_admin_roles.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12370.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_roles_view_model.g.dart';

class AdminRolesView extends StatelessWidget {
  const AdminRolesView({super.key, required this.state, required this.actions});
  final AdminRolesState state;
  final AdminRolesActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminRolesData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminRolesData v) {
    return PageHeader(eyebrow: 'CONTROLS · ROLES', title: 'Roles');
  }
}

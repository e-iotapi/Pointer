// GENERATED from tools/figma/design/screens/m_admin_grant.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12457.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_grant_view_model.g.dart';

class AdminGrantView extends StatelessWidget {
  const AdminGrantView({super.key, required this.state, required this.actions});
  final AdminGrantState state;
  final AdminGrantActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminGrantData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminGrantData v) {
    return PageHeader(eyebrow: 'NEW GRANT', title: 'Appoint someone');
  }
}

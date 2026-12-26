// GENERATED from tools/figma/design/screens/m_admin_open_as.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12426.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_open_as_view_model.g.dart';

class AdminOpenAsView extends StatelessWidget {
  const AdminOpenAsView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminOpenAsState state;
  final AdminOpenAsActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminOpenAsData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminOpenAsData v) {
    return PageHeader(
      eyebrow: 'OWNER · TESTING AND DEVELOPMENT',
      title: 'Open Pointer as',
    );
  }
}

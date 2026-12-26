// GENERATED from tools/figma/design/screens/m_admin_gate.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12471.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_gate_view_model.g.dart';

class AdminGateView extends StatelessWidget {
  const AdminGateView({super.key, required this.state, required this.actions});
  final AdminGateState state;
  final AdminGateActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminGateData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminGateData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Compulsory reviews');
  }
}

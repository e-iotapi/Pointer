// GENERATED from tools/figma/design/screens/m_admin_audit_log.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12499.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_audit_log_view_model.g.dart';

class AdminAuditLogView extends StatelessWidget {
  const AdminAuditLogView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminAuditLogState state;
  final AdminAuditLogActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminAuditLogData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminAuditLogData v) {
    return PageHeader(eyebrow: 'APPEND-ONLY', title: 'Audit log');
  }
}

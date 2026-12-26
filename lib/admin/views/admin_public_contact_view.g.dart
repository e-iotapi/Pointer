// GENERATED from tools/figma/design/screens/m_admin_public_contact.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12513.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_public_contact_view_model.g.dart';

class AdminPublicContactView extends StatelessWidget {
  const AdminPublicContactView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminPublicContactState state;
  final AdminPublicContactActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminPublicContactData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminPublicContactData v) {
    return PageHeader(
      eyebrow: 'CONFIG · PUBLIC · OWNERS AND ADMINS',
      title: 'Public contact',
    );
  }
}

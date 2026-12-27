// GENERATED from tools/figma/design/screens/m_admin_people.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12342.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_people_view_model.g.dart';

class AdminPeopleView extends StatelessWidget {
  const AdminPeopleView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminPeopleState state;
  final AdminPeopleActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminPeopleData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminPeopleData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Maintainers');
  }
}

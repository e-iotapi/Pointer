// GENERATED from tools/figma/design/screens/m_admin_publish.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12443.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_publish_view_model.g.dart';

class AdminPublishView extends StatelessWidget {
  const AdminPublishView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminPublishState state;
  final AdminPublishActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminPublishData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminPublishData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Publish catalogue');
  }
}

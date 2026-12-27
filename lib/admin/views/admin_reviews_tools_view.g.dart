// GENERATED from tools/figma/design/screens/m_admin_reviews_tools.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12412.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_reviews_tools_view_model.g.dart';

class AdminReviewsToolsView extends StatelessWidget {
  const AdminReviewsToolsView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminReviewsToolsState state;
  final AdminReviewsToolsActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminReviewsToolsData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminReviewsToolsData v) {
    return PageHeader(eyebrow: 'CONTROLS · REVIEWS', title: 'Reviews');
  }
}

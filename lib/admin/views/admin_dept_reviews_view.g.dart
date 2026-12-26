// GENERATED from tools/figma/design/screens/m_admin_dept_reviews.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12485.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'admin_dept_reviews_view_model.g.dart';

class AdminDeptReviewsView extends StatelessWidget {
  const AdminDeptReviewsView({
    super.key,
    required this.state,
    required this.actions,
  });
  final AdminDeptReviewsState state;
  final AdminDeptReviewsActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final AdminDeptReviewsData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, AdminDeptReviewsData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Reviews');
  }
}

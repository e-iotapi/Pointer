// GENERATED from tools/figma/design/screens/contrib_pending.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12311.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'contrib_pending_view_model.g.dart';

class ContribPendingView extends StatelessWidget {
  const ContribPendingView({
    super.key,
    required this.state,
    required this.actions,
  });
  final ContribPendingState state;
  final ContribPendingActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ContribPendingData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ContribPendingData v) {
    return PageHeader(eyebrow: 'CONTRIBUTE', title: 'Application sent');
  }
}

// GENERATED from tools/figma/design/screens/contrib_apply.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12255.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'contrib_apply_view_model.g.dart';

class ContribApplyView extends StatelessWidget {
  const ContribApplyView({
    super.key,
    required this.state,
    required this.actions,
  });
  final ContribApplyState state;
  final ContribApplyActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ContribApplyData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ContribApplyData v) {
    return PageHeader(eyebrow: 'CONTRIBUTE', title: 'Apply');
  }
}

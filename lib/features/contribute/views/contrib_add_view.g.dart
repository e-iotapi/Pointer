// GENERATED from tools/figma/design/screens/contrib_add.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12269.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'contrib_add_view_model.g.dart';

class ContribAddView extends StatelessWidget {
  const ContribAddView({super.key, required this.state, required this.actions});
  final ContribAddState state;
  final ContribAddActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ContribAddData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ContribAddData v) {
    return PageHeader(eyebrow: 'CONTRIBUTE', title: 'Add links');
  }
}

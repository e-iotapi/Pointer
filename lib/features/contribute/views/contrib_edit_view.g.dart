// GENERATED from tools/figma/design/screens/contrib_edit.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12283.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'contrib_edit_view_model.g.dart';

class ContribEditView extends StatelessWidget {
  const ContribEditView({
    super.key,
    required this.state,
    required this.actions,
  });
  final ContribEditState state;
  final ContribEditActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ContribEditData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ContribEditData v) {
    return PageHeader(eyebrow: 'CONTRIBUTE', title: 'Edit link');
  }
}

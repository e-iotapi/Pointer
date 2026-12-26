// GENERATED from tools/figma/design/screens/marks_setup.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12067.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'marks_setup_view_model.g.dart';

class MarksSetupView extends StatelessWidget {
  const MarksSetupView({super.key, required this.state, required this.actions});
  final MarksSetupState state;
  final MarksSetupActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final MarksSetupData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, MarksSetupData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Course setup', close: true);
  }
}

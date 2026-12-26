// GENERATED from tools/figma/design/screens/marks_scheme.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12094.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'marks_scheme_view_model.g.dart';

class MarksSchemeView extends StatelessWidget {
  const MarksSchemeView({
    super.key,
    required this.state,
    required this.actions,
  });
  final MarksSchemeState state;
  final MarksSchemeActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final MarksSchemeData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, MarksSchemeData v) {
    return PageHeader(eyebrow: v.eyebrow, title: 'Evaluation scheme');
  }
}

// GENERATED from tools/figma/design/screens/rev_professor.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12139.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'rev_professor_view_model.g.dart';

class RevProfessorView extends StatelessWidget {
  const RevProfessorView({
    super.key,
    required this.state,
    required this.actions,
  });
  final RevProfessorState state;
  final RevProfessorActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final RevProfessorData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, RevProfessorData v) {
    return PageHeader(eyebrow: v.eyebrow, title: v.title);
  }
}

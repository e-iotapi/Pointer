// GENERATED from tools/figma/design/screens/rev_compulsory.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12153.

import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'rev_compulsory_view_model.g.dart';

class RevCompulsoryView extends StatelessWidget {
  const RevCompulsoryView({
    super.key,
    required this.state,
    required this.actions,
  });
  final RevCompulsoryState state;
  final RevCompulsoryActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final RevCompulsoryData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, RevCompulsoryData v) {
    return PageHeader(eyebrow: 'COMPULSORY REVIEWS', title: 'Pick electives');
  }
}

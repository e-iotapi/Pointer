// GENERATED from tools/figma/design/screens/sem_actual.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:3030.

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'sem_actual_view_model.g.dart';

class SemActualView extends StatelessWidget {
  const SemActualView({super.key, required this.state, required this.actions});
  final SemActualState state;
  final SemActualActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final SemActualData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, SemActualData v) {
    final p = AppPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: p.background),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.gutter,
          vertical: Space.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [if (v.showSummary) v.summary, v.pills],
        ),
      ),
    );
  }
}

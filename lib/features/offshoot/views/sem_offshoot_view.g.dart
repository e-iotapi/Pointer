// GENERATED from tools/figma/design/screens/sem_offshoot.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12037.

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'sem_offshoot_view_model.g.dart';

class SemOffshootView extends StatelessWidget {
  const SemOffshootView({
    super.key,
    required this.state,
    required this.actions,
  });
  final SemOffshootState state;
  final SemOffshootActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final SemOffshootData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, SemOffshootData v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: Space.sm,
      children: [
        Flexible(
          child: Text(
            v.total,
            style: style.text.display.copyWith(color: p.onHero),
          ),
        ),
        Flexible(
          child: Text(
            v.outOf,
            style: style.text.title.copyWith(color: p.onHeroMuted),
          ),
        ),
      ],
    );
  }
}

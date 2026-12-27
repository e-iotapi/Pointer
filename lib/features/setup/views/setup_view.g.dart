// GENERATED from tools/figma/design/screens/s_setup.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12015.

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'setup_view_model.g.dart';

class SetupView extends StatelessWidget {
  const SetupView({super.key, required this.state, required this.actions});
  final SetupState state;
  final SetupActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final SetupData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, SetupData v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Space.xxs,
      children: [
        Text(
          'ONE-TIME SETUP',
          style: style.text.label.copyWith(color: p.textMuted),
        ),
        Semantics(
          header: true,
          child: Text(
            'Your degree',
            style: style.text.title.copyWith(color: p.text),
          ),
        ),
      ],
    );
  }
}

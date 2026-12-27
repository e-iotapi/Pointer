// GENERATED from tools/figma/design/screens/cal_month.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:3609.

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:flutter/material.dart';
import 'cal_month_view_model.g.dart';

class CalMonthView extends StatelessWidget {
  const CalMonthView({super.key, required this.state, required this.actions});
  final CalMonthState state;
  final CalMonthActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final CalMonthData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, CalMonthData v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                v.heading,
                style: style.text.section.copyWith(color: p.text),
              ),
            ],
          ),
        ),
        if (v.showClear) v.clear,
        if (v.showRemaining)
          Flexible(
            child: Text(
              v.remaining,
              style: style.text.caption.copyWith(color: p.textMuted),
            ),
          ),
      ],
    );
  }
}

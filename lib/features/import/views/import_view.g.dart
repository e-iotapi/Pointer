// GENERATED from tools/figma/design/screens/s_import.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12028.

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:flutter/material.dart';
import 'import_view_model.g.dart';

class ImportView extends StatelessWidget {
  const ImportView({super.key, required this.state, required this.actions});
  final ImportState state;
  final ImportActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final ImportData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, ImportData v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Space.md,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Space.xxs,
            children: [
              Text(
                v.eyebrow,
                style: style.text.label.copyWith(color: p.textMuted),
              ),
              Semantics(
                header: true,
                child: Text(
                  'Bring your grades in',
                  style: style.text.title.copyWith(color: p.text),
                ),
              ),
            ],
          ),
        ),
        CircleIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          onPressed: actions.onBack,
          size: Sizes.minTouch,
        ),
      ],
    );
  }
}

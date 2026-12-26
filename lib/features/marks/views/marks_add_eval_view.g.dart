// GENERATED from tools/figma/design/screens/marks_add_eval.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 144:12078.

import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'marks_add_eval_view_model.g.dart';

class MarksAddEvalView extends StatelessWidget {
  const MarksAddEvalView({
    super.key,
    required this.state,
    required this.actions,
  });
  final MarksAddEvalState state;
  final MarksAddEvalActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final MarksAddEvalData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, MarksAddEvalData v) {
    return PageHeader(
      eyebrow: v.eyebrow,
      title: v.title,
      onBack: actions.onClose,
      close: true,
      actions: [
        if (v.canDelete)
          CircleIconButton(
            icon: Icons.delete_outline_rounded,
            tooltip: 'Delete component',
            onPressed: actions.onDelete,
            size: Sizes.minTouch,
          ),
      ],
    );
  }
}

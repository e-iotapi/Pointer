// GENERATED from tools/figma/design/screens/s_more.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 126:4213.

import 'package:cgpa_calculator/features/more/more_parts.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'more_view_model.g.dart';

class MoreView extends StatelessWidget {
  const MoreView({super.key, required this.state, required this.actions});
  final MoreState state;
  final MoreActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final MoreData v => _data(context, v),
    };
  }

  Widget _data(BuildContext context, MoreData v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return PageFrame(
      header: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                    'More',
                    style: style.text.title.copyWith(color: p.text),
                  ),
                ),
              ],
            ),
          ),
          if (v.showBack)
            CircleIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onPressed: actions.onBack,
            ),
        ],
      ),
      children: [
        MoreRepresentativesCard(onTap: actions.onOpenRepresentatives),
        MoreEntryCards(),
        if (v.showCampus) MoreCampusNote(campus: v.campus),
      ],
    );
  }
}

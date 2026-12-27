// GENERATED from tools/figma/design/screens/s_stats.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 68:3372.

import 'package:cgpa_calculator/features/stats/widgets/stats_tabs.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:flutter/material.dart';
import 'stats_view_model.g.dart';

class StatsView extends StatelessWidget {
  const StatsView({super.key, required this.state, required this.actions});
  final StatsState state;
  final StatsActions actions;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      final StatsProgression v => _progression(context, v),
      final StatsDegree v => _degree(context, v),
      final StatsMinor v => _minor(context, v),
      final StatsComingSoon v => _comingSoon(context, v),
    };
  }

  Widget _progression(BuildContext context, StatsProgression v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: Space.gutter,
            top: Space.lg,
            right: Space.gutter,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: Space.md,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Progression',
                      style: style.text.button.copyWith(color: p.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Where you land',
                      style: style.text.title.copyWith(color: p.text),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
          ),
        ),
        StatsTabs(
          selected: 'progression',
          minor: v.hasMinor,
          onSelect: actions.onSelectTab,
        ),
        Expanded(child: v.body),
      ],
    );
  }

  Widget _degree(BuildContext context, StatsDegree v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: Space.gutter,
            top: Space.lg,
            right: Space.gutter,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: Space.md,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.eyebrow,
                      style: style.text.button.copyWith(color: p.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Degree progress',
                      style: style.text.title.copyWith(color: p.text),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
          ),
        ),
        StatsTabs(
          selected: 'degree',
          minor: v.hasMinor,
          onSelect: actions.onSelectTab,
        ),
        Expanded(child: v.body),
      ],
    );
  }

  Widget _minor(BuildContext context, StatsMinor v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: Space.gutter,
            top: Space.lg,
            right: Space.gutter,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: Space.md,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.eyebrow,
                      style: style.text.button.copyWith(color: p.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Minor requirements',
                      style: style.text.title.copyWith(color: p.text),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
          ),
        ),
        StatsTabs(
          selected: 'minor',
          minor: true,
          onSelect: actions.onSelectTab,
        ),
        Expanded(child: v.body),
      ],
    );
  }

  Widget _comingSoon(BuildContext context, StatsComingSoon v) {
    final p = AppPalette.of(context);
    final style = AppStyle.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: Space.gutter,
            top: Space.lg,
            right: Space.gutter,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: Space.md,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.eyebrow,
                      style: style.text.button.copyWith(color: p.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Degree progress',
                      style: style.text.title.copyWith(color: p.text),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
          ),
        ),
        Expanded(child: v.body),
      ],
    );
  }
}

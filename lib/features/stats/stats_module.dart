import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:go_router/go_router.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/features/stats/stats_page.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:flutter/material.dart';

StatsPage _page() => StatsPage(discipline: AppSettings.instance.discipline);

/// The Stats page and its button in the Home header.
final statsModule = FeatureModule(
  id: 'stats',
  routes: [GoRoute(path: 'stats', builder: (_, _) => _page())],
  homeEntries: [
    HomeEntry(
      id: 'stats',
      order: 20,
      tourId: 'statsbtn',
      builder:
          (context, size) => CircleIconButton(
            icon: Icons.show_chart_rounded,
            tooltip: 'Stats',
            onPressed: () => openRoute(context, Routes.stats),
            size: size,
          ),
    ),
  ],
  bare: {Routes.stats: (_, _) => _page()},
);

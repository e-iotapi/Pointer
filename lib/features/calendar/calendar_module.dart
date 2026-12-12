import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The Calendar page and its button in the Home header.
final calendarModule = FeatureModule(
  id: 'calendar',
  routes: [GoRoute(path: 'calendar', builder: (_, _) => const CalendarPage())],
  homeEntries: [
    HomeEntry(
      id: 'calendar',
      order: 10,
      tourId: 'calendar',
      builder:
          (context, size) => CircleIconButton(
            icon: Icons.calendar_today_outlined,
            tooltip: 'Calendar',
            onPressed: () async {
              await openRoute(context, Routes.calendar);
              homeStale.value++;
            },
            size: size,
          ),
    ),
  ],
  bare: {Routes.calendar: (_, _) => const CalendarPage()},
);

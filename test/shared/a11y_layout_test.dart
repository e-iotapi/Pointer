// Key student screens at 320 wide with 200% text: no overflow or layout
// error. student_screens_test covers 390, 320 and 320 at 150%.
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page.dart';
import 'package:cgpa_calculator/features/more/more_page.dart';
import 'package:cgpa_calculator/features/stats/stats_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    offeringSource = publishedOfferings();
  });
  tearDownAll(() => offeringSource = null);

  const frames = <Frame>[('320x2', Size(320, 640), 2)];
  final screens = <(String, Widget Function())>[
    ('s_more', () => const MorePage()),
    ('s_calendar', () => const CalendarPage()),
    ('s_stats', () => const StatsPage(discipline: 'B3A7')),
  ];
  for (final (name, screen) in screens) {
    testWidgets('$name at 320 and 200% text', (t) async {
      final errors = await renderScreen(t, name, screen, frames: frames);
      expect(errors, isEmpty);
    });
  }
}

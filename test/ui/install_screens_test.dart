// The install reminder in its three states, and Home with it in place.
//
//   SHOTS_DIR=/some/dir flutter test test/ui/install_screens_test.dart
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/shared/sheets/install_reminder.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/semester_page.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';
import '../install/install_reminder_test.dart' show iphone, pixel;

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
  });
  tearDown(() => InstallReminder.debugEnv = null);

  InstallEnv env(String ua, {bool ready = false}) => InstallEnv(
    ua: ua,
    touch: true,
    standalone: false,
    promptReady: () => ready,
    prompt: () => true,
    listen: (_) => () {},
  );

  final cards = <(String, String, bool)>[
    ('install_ios', iphone, false),
    ('install_android', pixel, true),
    ('install_android_fallback', pixel, false),
    ('install_inapp', '$iphone Instagram 300', false),
  ];
  for (final (name, ua, ready) in cards) {
    testWidgets(name, (t) async {
      InstallReminder.debugEnv = env(ua, ready: ready);
      InstallReminder.dismissed = false;
      final errors = await renderScreen(
        t,
        name,
        () => const Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(Space.gutter),
              child: Align(
                alignment: Alignment.topCenter,
                child: InstallReminder(),
              ),
            ),
          ),
        ),
      );
      expectRender(name, errors, const {});
    });
  }

  testWidgets('home_install', (t) async {
    InstallReminder.debugEnv = env(iphone);
    InstallReminder.dismissed = false;
    final courses = allCourses();
    final sem = courses.first.sem;
    final errors = await renderScreen(
      t,
      'home_install',
      () => Scaffold(
        body: SemesterView(
          data: SemesterData.from(
            allCourses: courses,
            visible: courses.where((c) => c.sem == sem).toList(),
            sem: sem,
            semesters: semestersFor('B3A7'),
            discipline: 'B3A7',
            mode: SemesterMode.actual,
            sort: CourseSort.creditsAsc,
            profileNames: const [
              'Actual',
              'Expected',
              'Profile 3',
              'Profile 4',
              'Profile 5',
            ],
          ),
          greeting: 'Good evening',
          name: 'Siddharth',
          onSemesterSelected: (_) {},
          onSortSelected: (_) {},
          onExport: () {},
          onAddCourse: () {},
          onCourseTap: (_, _) {},
          onGradePicked: (_, _) {},
          onClearRequested: () {},
          onSwipe: (_) {},
          onOpenSettings: () {},
          onToggleTheme: () {},
        ),
      ),
    );
    expectRender('home_install', errors, const {});
  });
}

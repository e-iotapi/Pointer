// The install popup over Home in its four phone states and on an iPad.
//
//   SHOTS_DIR=/some/dir flutter test test/ui/install_screens_test.dart
@Tags(['ui_render'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/shared/sheets/install_reminder.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/semester_page.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';
import '../install/install_reminder_test.dart' show ipadAsMac, iphone, pixel;

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
  });
  tearDown(() {
    InstallReminder.debugEnv = null;
    InstallReminder.shown = false;
    tourActive = false;
  });

  InstallEnv env(String ua, {bool ready = false}) => InstallEnv(
    ua: ua,
    touch: true,
    standalone: false,
    promptReady: () => ready,
    prompt: () => true,
    listen: (_) => () {},
  );

  /// Home with the popup open over it (its 600 ms timer fires in settle).
  Widget home() {
    InstallReminder.shown = false;
    final courses = allCourses();
    final sem = courses.first.sem;
    return Scaffold(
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
    );
  }

  final cards = <(String, String, bool)>[
    ('install_ios', iphone, false),
    ('install_android', pixel, true),
    ('install_android_fallback', pixel, false),
    ('install_inapp', '$iphone Instagram 300', false),
  ];

  /// A plain page with the popup opened by its button (no scrim contrast noise).
  Widget plain() {
    InstallReminder.shown = false;
    return launcher((c) => InstallReminder.maybeShow(c));
  }

  for (final (name, ua, ready) in cards) {
    testWidgets(name, (t) async {
      InstallReminder.debugEnv = env(ua, ready: ready);
      final errors = await renderScreen(
        t,
        name,
        plain,
        open: (t) async {
          await tapLauncher(t);
        },
      );
      expectRender(name, errors, const {});
    });
  }

  testWidgets('install_ipad', (t) async {
    InstallReminder.debugEnv = env(ipadAsMac);
    final errors = await renderScreen(
      t,
      'install_ipad',
      plain,
      open: (t) async {
        await tapLauncher(t);
      },
      tall: 1180,
      frames: [('820', const Size(820, 1180), 1)],
    );
    expectRender('install_ipad', errors, const {});
  });

  // 2x pictures with Home dimmed behind the popup (the scrim makes the
  // contrast check noisy, so they stay out of ui_check):
  //   DRAW=<dir> flutter test test/ui/install_screens_test.dart
  final draw = Platform.environment['DRAW'];
  for (final (name, ua, size) in [
    if (draw != null) ...[
      ('install_home_phone', iphone, const Size(390, 844)),
      ('install_home_ipad', ipadAsMac, const Size(820, 1180)),
    ],
  ]) {
    testWidgets(name, (t) async {
      InstallReminder.debugEnv = env(ua);
      await renderScreen(
        t,
        name,
        home,
        tall: size.height,
        frames: [('${size.width.toInt()}', size, 1)],
        open: (t) async {
          final c = t.element(find.byType(Navigator).first);
          final dark = Theme.of(c).brightness == Brightness.dark;
          final box =
              t.renderObject(find.byType(RepaintBoundary).first)
                  as RenderRepaintBoundary;
          await t.runAsync(() async {
            final img = await box.toImage(pixelRatio: 2);
            final png = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '$draw/${name}_${dark ? 'dark' : 'light'}_${size.width.toInt()}.png',
            ).writeAsBytesSync(png!.buffer.asUint8List());
          });
        },
      );
    });
  }

  testWidgets('Home shows the popup by itself after about 600 ms, once', (
    t,
  ) async {
    InstallReminder.debugEnv = env(iphone);
    await t.pumpWidget(MaterialApp(home: home()));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Add Pointer to your Home Screen'), findsNothing);
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Add Pointer to your Home Screen'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpWidget(const SizedBox());
    // Home built again in the same visit: no second popup.
    InstallReminder.debugEnv = env(iphone);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              InstallReminder.maybeShow(c);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Add Pointer to your Home Screen'), findsNothing);
  });

  testWidgets('no popup while the tour is active; shown stays false', (
    t,
  ) async {
    InstallReminder.debugEnv = env(iphone);
    tourActive = true;
    await t.pumpWidget(MaterialApp(home: home()));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Add Pointer to your Home Screen'), findsNothing);
    expect(InstallReminder.shown, isFalse);
  });
}

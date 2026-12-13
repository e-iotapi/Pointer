// The admin Timetable page, the read-only viewer and a student's Past semesters, over fake
// Firestore data (test/helpers/fake_timetable.dart).
import 'package:cgpa_calculator/admin/admin.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/shared/widgets/timetable_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fake_timetable.dart';
import '../helpers/fonts.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    await seedTimetableDocs(sharedDb);
  });

  Future<void> shows(
    WidgetTester t,
    String name,
    Widget Function() screen,
    As who,
    Future<void> Function(WidgetTester) check, {
    double tall = 844,
  }) async {
    final errors = await renderScreen(
      t,
      name,
      screen,
      who: who,
      tall: tall,
      open: check,
    );
    expect(errors, isEmpty);
  }

  testWidgets('owner: three campus pills, the LIVE row and an OLD row', (
    t,
  ) async {
    await shows(
      t,
      'tt_home_owner',
      () => const TimetableHome(campus: 'goa'),
      As.owner,
      (t) async {
        expect(find.text('Hyd'), findsOneWidget);
        expect(find.text('LIVE'), findsOneWidget);
        expect(find.text('OLD'), findsOneWidget);
        expect(find.text('2026-27 Sem 1'), findsOneWidget);
        expect(find.text('2025-26 Sem 2'), findsOneWidget);
      },
    );
  });

  testWidgets('admin sees their own campus only', (t) async {
    await shows(
      t,
      'tt_home_admin',
      () => const TimetableHome(campus: 'hyderabad'),
      As.admin,
      (t) async {
        expect(find.text('Hyd'), findsNothing);
        expect(
          find.text('HYDERABAD'),
          findsOneWidget,
        ); // the campus label, no pills
        expect(
          find.text('Nothing published yet for Hyderabad.'),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets('tapping the old semester shows its sections, read-only', (
    t,
  ) async {
    await shows(
      t,
      'tt_home_tap',
      () => const TimetableHome(campus: 'goa'),
      As.owner,
      (t) async {
        await t.tap(find.text('2025-26 Sem 2'));
        await settle(t);
        expect(
          find.text('Read-only. This is an earlier semester.'),
          findsOneWidget,
        );
        await t.tap(find.textContaining('AAA F111'));
        await settle(t);
        expect(
          find.textContaining('L1 · Mon Wed Fri 9:00-10:00 · F101 · A Teacher'),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets(
    'the live view has no Read-only note, and the search narrows the list',
    (t) async {
      await shows(
        t,
        'tt_view_live',
        () => const TimetableViewPage(campus: 'goa', sem: '2026-1', live: true),
        As.admin,
        (t) async {
          expect(find.textContaining('Read-only'), findsNothing);
          await t.enterText(find.byType(TextField), 'gadget');
          await settle(t);
          expect(find.textContaining('CCC F311'), findsOneWidget);
          expect(find.textContaining('AAA F111'), findsNothing);
        },
      );
    },
  );

  testWidgets(
    'Controls shows the Timetable row for an owner and an admin, not a president',
    (t) async {
      await shows(t, 'tt_controls_owner', () => const AdminHome(), As.owner, (
        t,
      ) async {
        // 640-high frames do not build the Tools list.
        if (t.view.physicalSize.height >= 4000) {
          expect(find.text('Timetable'), findsOneWidget);
        }
      }, tall: 2400);
      await shows(t, 'tt_controls_admin', () => const AdminHome(), As.admin, (
        t,
      ) async {
        // 640-high frames do not build the Tools list.
        if (t.view.physicalSize.height >= 4000) {
          expect(find.text('Timetable'), findsOneWidget);
        }
      }, tall: 2400);
      await shows(
        t,
        'tt_controls_pres',
        () => const AdminHome(),
        As.president,
        (t) async {
          expect(find.text('Timetable'), findsNothing);
        },
        tall: 2400,
      );
    },
  );

  testWidgets('a student sees past semesters without the live one', (t) async {
    await shows(
      t,
      'tt_past',
      () => const PastSemestersPage(campus: 'goa', liveSem: '2026-1'),
      As.student,
      (t) async {
        expect(find.text('2025-26 Sem 2'), findsOneWidget);
        expect(find.text('2026-27 Sem 1'), findsNothing);
      },
    );
  });

  test('sectionLine groups days by time', () {
    final s = TtSection.fromJson({
      'ty': 'L',
      'no': 2,
      'prof': ['A', 'B'],
      'room': 'C1',
      'slots': [
        {'d': 1, 's': 540, 'e': 590},
        {'d': 3, 's': 540, 'e': 590},
        {'d': 2, 's': 660, 'e': 710},
      ],
    });
    expect(
      sectionLine(s),
      'L2 · Mon Wed 9:00-9:50 · Tue 11:00-11:50 · C1 · A, B',
    );
  });
}

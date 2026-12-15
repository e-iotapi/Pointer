// With FIGMA_OUT set, draws the Calendar month view's states no other test
// exports: timetable error, "we added your courses" note, an empty Events
// filter and offline. Stems: cal_month__<state>_<mode>_<width>.
import 'package:cgpa_calculator/core/platform/online_stub.dart' as net;
import 'package:cgpa_calculator/core/timetable/calendar_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_data.dart';
import '../../helpers/fake_timetable.dart';
import '../../helpers/figma_frames.dart';
import '../../helpers/fonts.dart';

// Wednesday 23 Sep 2026, as test/ui/calendar_screens_test.dart.
final _now = DateTime(2026, 9, 23, 10, 30);
const _aaa = 'AAA F111';

void main() {
  setUpAll(() async {
    if (figmaOut == null) return;
    await loadAppFonts();
    await seedAll();
  });

  Future<void> draw(
    WidgetTester t,
    String stem, {
    Timetable? tt,
    bool fail = false,
    bool picked = true,
    Future<void> Function(WidgetTester t)? open,
  }) async {
    // Unpicked: a fresh store per frame, which the page adopts and fills itself.
    final once = CalendarStore(MemBox(), profile: 1);
    if (picked) {
      await once.adopt('goa', '2026-1');
      await once.addCourse(fakeTimetable().courses[_aaa]!, [
        '$_aaa|L1',
        '$_aaa|T1',
      ]);
    }
    final errors = await renderScreen(
      t,
      stem,
      () => CalendarPage(
        today: _now,
        timetables: FakeTimetableStore(
          fail ? null : (tt ?? fakeTimetable()),
          fail: fail,
        ),
        campus: 'goa',
        calendar: picked ? once : CalendarStore(MemBox(), profile: 1),
        prefs: MemBox(),
      ),
      open: open,
    );
    expect(errors, isEmpty, reason: stem);
  }

  testWidgets('cal_month timetable_error', (t) async {
    if (figmaOut == null) return;
    await draw(
      t,
      'cal_month__error',
      fail: true,
      open: (t) async => expect(find.text('Try again'), findsOneWidget),
    );
  });

  testWidgets('cal_month courses_added_notice', (t) async {
    if (figmaOut == null) return;
    // The student's own current course is in the timetable and nothing is picked yet.
    final j = fakeTimetable().toJson();
    final courses = j['courses'] as Map;
    courses[takingId] = courses.remove(_aaa);
    await draw(
      t,
      'cal_month__added',
      tt: Timetable.fromJson(j),
      picked: false,
      open: (t) async => expect(find.text('Got it'), findsOneWidget),
    );
  });

  testWidgets('cal_month filter_empty', (t) async {
    if (figmaOut == null) return;
    // No campus dates at all, so the Events filter has nothing to list.
    final j = fakeTimetable().toJson();
    j['events'] = [];
    await draw(
      t,
      'cal_month__filter_empty',
      tt: Timetable.fromJson(j),
      open: (t) async {
        await t.tap(find.text('Events'));
        await settle(t);
        expect(find.text('No campus dates here.'), findsOneWidget);
      },
    );
  });

  testWidgets('cal_month offline', (t) async {
    if (figmaOut == null) return;
    net.stubOnline = false;
    addTearDown(() => net.stubOnline = true);
    await draw(t, 'cal_month__offline');
  });
}

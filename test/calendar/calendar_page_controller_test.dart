import 'package:cgpa_calculator/features/calendar/calendar_page_controller.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page.dart' show isPastClass;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';

CalendarPageController _c() =>
    CalendarPageController(today: DateTime(2026, 12, 12), campus: 'goa');

void main() {
  test('starts on the month and day that hold today', () {
    final c = _c();
    expect(c.month, DateTime(2026, 12));
    expect(c.focus, '2026-12-12');
    expect(c.todayStr, '2026-12-12');
    expect(c.campus, 'goa');
    expect(c.loaded, isFalse);
  });

  test('stepMonth crosses a year and clears the selected day (BUG-24)', () {
    final c = _c()..selected = DateTime(2026, 12, 3);
    c.stepMonth(1);
    expect(c.month, DateTime(2027, 1));
    expect(c.selected, isNull);
    c.stepMonth(-2);
    expect(c.month, DateTime(2026, 11));
  });

  test('stepFocus moves the day by days, a week by seven', () {
    final c = _c();
    c.stepFocus(1);
    expect(c.focus, '2026-12-13');
    c.stepFocus(-7);
    expect(c.focus, '2026-12-06');
  });

  test('a write with no overrides loaded does nothing', () async {
    expect(await _c().write((_) async => fail('not called')), isNull);
  });

  test('no overrides: the state is the empty one', () {
    expect(_c().state.picks, isEmpty);
  });

  test('going back before the live semester starts asks for earlier semesters', () {
    final c = _c();
    expect(c.needsPast('2026-01-01'), isFalse); // no timetable yet
    c.tt = Timetable(campus: 'goa', sem: '2026-1', publishedAt: 0, marker: 1, courses: {});
    expect(c.needsPast(c.tt!.semStart()), isFalse);
    expect(c.needsPast('2026-01-01'), isTrue);
  });

  group('earlier semesters', () {
    setUpAll(seedAll);
    Timetable live() => Timetable(campus: 'goa', sem: '2026-1', publishedAt: 0, marker: 1, courses: {});
    Occurrence occ(OccKind k, String d) => Occurrence(id: 'x', courseId: 'c', title: 't', kind: k, date: d, start: 0, end: 60);

    test('only a class before the live semester is read-only (custom events and marks stay tappable)', () {
      final t = live(), before = '2026-01-12';
      expect(isPastClass(occ(OccKind.cls, before), t), isTrue);
      expect(isPastClass(occ(OccKind.custom, before), t), isFalse);
      expect(isPastClass(occ(OccKind.mark, before), t), isFalse);
      expect(isPastClass(occ(OccKind.cls, t.semStart()), t), isFalse);
    });

    test('no store yet does not latch an empty list; a later call retries', () async {
      final c = _c()..tt = live();
      expect(await c.loadPast('2025-09-01', '2025-09-07'), isFalse);
      expect(await c.loadPast('2025-09-01', '2025-09-07', admin: _Store('2025-1')), isTrue);
      expect(c.past.keys, ['2025-1']);
    });

    test('a semester starting 2 Jan is not skipped', () async {
      final c = _c()..tt = Timetable(campus: 'goa', sem: '2027-1', publishedAt: 0, marker: 1, courses: {});
      expect(await c.loadPast('2027-01-02', '2027-01-03', admin: _Store('2026-2')), isTrue);
    });
  });
}

class _Store implements TimetableAdminStore {
  _Store(this.sem);
  final String sem;
  @override
  Future<List<TtSemInfo>> pastSemesters(String campus) async => [TtSemInfo(sem: sem, chunks: 1, publishedAt: 0, marker: 1)];
  @override
  Future<Timetable?> semester(String campus, String s, {bool fresh = false}) async =>
      Timetable(campus: 'goa', sem: s, publishedAt: 0, marker: 1, courses: {});
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

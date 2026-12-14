import 'package:cgpa_calculator/features/calendar/calendar_page_controller.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('going back before the live semester starts asks for the previous one, once', () {
    final c = _c();
    expect(c.needsPrev('2026-01-01'), isFalse); // no timetable yet
    c.tt = Timetable(campus: 'goa', sem: '2026-1', publishedAt: 0, marker: 1, courses: {});
    expect(c.needsPrev(c.tt!.semStart()), isFalse);
    expect(c.needsPrev('2026-01-01'), isTrue);
  });
}

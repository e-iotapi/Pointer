import 'package:cgpa_calculator/core/calendar/days.dart';
import 'package:cgpa_calculator/core/calendar/item.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:flutter_test/flutter_test.dart';

class _S extends CalendarSource {
  _S(this.id);
  @override
  final String id;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  test('mondayOf: a Sunday belongs to the week that ended on it', () {
    expect(mondayOf('2026-12-13'), '2026-12-07'); // Sunday
    expect(mondayOf('2026-12-07'), '2026-12-07'); // Monday
  });

  test('addDays crosses month and year ends and leap days', () {
    expect(addDays('2026-01-31', 1), '2026-02-01');
    expect(addDays('2026-12-31', 1), '2027-01-01');
    expect(addDays('2027-01-01', -1), '2026-12-31');
    expect(addDays('2028-02-28', 1), '2028-02-29');
    expect(addDays('2026-03-28', 3), '2026-03-31'); // no DST shift
  });

  test('dayStr pads and dateLabel reads', () {
    expect(dayStr(DateTime(2026, 3, 5)), '2026-03-05');
    expect(dateLabel('2026-10-05'), 'Mon 5 Oct');
  });

  test('clock helpers', () {
    expect(clock(0), '12:00 AM');
    expect(clock(1440), '12:00 AM');
    expect(clock(13 * 60 + 5), '1:05 PM');
    expect(parseClock('9'), 9 * 60);
    expect(parseClock('3'), 15 * 60);
    expect(parseClock('9:30 pm'), 21 * 60 + 30);
    expect(parseClock('25'), isNull);
  });

  test('CalItem is all-day without a start', () {
    const a = CalItem(
      id: 'ev:x',
      kind: CalKind.eval,
      title: 'x',
      date: '2026-12-01',
    );
    expect(a.allDay, isTrue);
    expect(a.repeat, isNull);
  });

  test('registry keeps order and refuses a duplicate id', () {
    final r = CalendarRegistry([_S('a'), _S('b')]);
    expect([for (final s in r.all) s.id], ['a', 'b']);
    expect(r['b']!.id, 'b');
    expect(() => r.add(_S('a')), throwsStateError);
  });
}

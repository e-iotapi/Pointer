import 'package:cgpa_calculator/shared/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('format', () {
    test('formatCredits drops a trailing .0', () {
      expect(formatCredits(24), '24');
      expect(formatCredits(0.5), '0.5');
      expect(formatCredits(3.5), '3.5');
    });

    test('marks2 and deltaWords', () {
      expect(marks2(14), '14');
      expect(marks2(2.756), '2.76');
      expect(deltaWords(-4.2), '4.20 behind');
      expect(deltaWords(1.56, 'of the class'), '1.56 ahead of the class');
    });

    test('dates', () {
      expect(shortDate('2026-08-25'), '25 Aug');
      expect(shortDate('not a date'), 'not a date');
      expect(isoDate(DateTime(2026, 9, 6)), '2026-09-06');
    });
  });
}

import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter_test/flutter_test.dart';

const _news = [
  'Excellent', 'Outstanding', 'Very Good', 'Good', 'Above Average', 'Average',
  'Below Average', 'Fair', 'Poor', 'Acceptable', 'Unacceptable', 'S', 'U',
  'Continuing', 'AC', 'AU', 'DP', 'EL', 'DEL', 'HEL', 'GA', 'TGA', 'I', 'NA',
  'RRA', 'XR', //
];

Course _c(String id, String sem, int g, [double cr = 4]) => Course(
  title: '',
  id: id,
  credits: cr,
  grade1: g,
  grade2: g,
  discipline: 'B3',
  sem: sem,
  elective: 'CDC',
);

double _cg(List<Course> cs) =>
    cumulativeTally(cs, discipline: 'B3', profile: Profile.actual).gpa;

void main() {
  test('every new label round-trips with codes -9 downward', () {
    for (var i = 0; i < _news.length; i++) {
      final code = reversegradecalc(_news[i]);
      expect(code, -9 - i, reason: _news[i]);
      expect(gradecalc(code), _news[i]);
    }
    expect(gradeWords(reversegradecalc('S')), 'Satisfactory');
    expect(gradeWords(reversegradecalc('GA')), 'Grade Awaited');
    expect(gradeWords(reversegradecalc('A')), 'A');
  });

  test('pickerGrades holds every label once', () {
    expect(pickerGrades.toSet().length, pickerGrades.length);
    for (final l in [...gradeValues.keys, '']) {
      if (l == 'CLR' || l == '') continue;
      expect(pickerGrades, contains(l));
    }
    expect(pickerGrades.last, '');
    expect(
      pickerGrades.sublist(
        pickerGrades.indexOf('ONG') + 1,
        pickerGrades.length - 1,
      ),
      _news,
    );
  });

  test('credit grades add shown credits only; symbols add nothing', () {
    final a = tally([_c('X', '1 - 1', 8)], Profile.actual);
    final b = tally([
      _c('X', '1 - 1', 8),
      _c('Y', '1 - 1', reversegradecalc('Good')),
      _c('Z', '1 - 1', reversegradecalc('S')),
      _c('W', '1 - 1', reversegradecalc('GA')),
      _c('V', '1 - 1', reversegradecalc('Unacceptable')),
    ], Profile.actual);
    expect(b.points, a.points);
    expect(b.gradedCredits, a.gradedCredits);
    expect(b.shownCredits, 12);
    expect(b.gpa, a.gpa);
  });

  group('repeats', () {
    test('E then B: only the B, credits once', () {
      final cs = [_c('X', '1 - 1', 2), _c('X', '2 - 1', 8)];
      expect(_cg(cs), 8);
      expect(
        cumulativeTally(
          cs,
          discipline: 'B3',
          profile: Profile.actual,
        ).shownCredits,
        4,
      );
    });
    test('later CLR, ONG or NC keeps the E', () {
      for (final g in [GradeCode.clr, GradeCode.ongoing, GradeCode.nc]) {
        expect(_cg([_c('X', '1 - 1', 2), _c('X', '2 - 1', g)]), 2);
      }
    });
    test('three attempts: latest letter grade only', () {
      final cs = [
        _c('X', '1 - 1', 2),
        _c('X', '2 - 1', 6),
        _c('X', '2 - 2', 9),
        _c('X', '3 - 1', GradeCode.nc),
      ];
      expect(_cg(cs), 9);
    });
    test('input order and unknown sem', () {
      final cs = [_c('X', '2 - 1', 8), _c('X', '1 - 1', 2), _c('X', '?', 10)];
      expect(_cg(cs), 8);
    });
    test('progression: old CGPA before the repeat, replaced from it on', () {
      final cs = [
        _c('X', '1 - 1', 2),
        _c('Y', '1 - 1', 10),
        _c('X', '2 - 1', 8),
        _c('Z', '2 - 1', 10),
      ];
      final p = progression(
        cs,
        semesters: const ['1 - 1', '1 - 2', '2 - 1'],
        discipline: 'B3',
        profile: Profile.actual,
      );
      expect(p[0].running.gpa, 6);
      expect(p[0].term.gpa, 6);
      expect(p[1].term.gpa, 9);
      expect(p[1].running.gpa, (8 * 4 + 10 * 4 + 10 * 4) / 12);
      expect(p[1].running.shownCredits, 12);
    });
    test('no repeats: running equals cumulative', () {
      final cs = [_c('X', '1 - 1', 2), _c('Y', '2 - 1', 8)];
      final p = progression(
        cs,
        semesters: const ['1 - 1', '2 - 1'],
        discipline: 'B3',
        profile: Profile.actual,
      );
      expect(p.last.running.gpa, _cg(cs));
    });
  });
}

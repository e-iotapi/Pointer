import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/forecast.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/grading/minor_progress.dart';
import 'package:cgpa_calculator/core/grading/requirements.dart';
import 'package:cgpa_calculator/core/models/minors.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter_test/flutter_test.dart';

const _news = [
  'Excellent', 'Outstanding', 'Very Good', 'Good', 'Above Average', 'Average',
  'Below Average', 'Fair', 'Poor', 'Acceptable', 'Unacceptable', 'S', 'U',
  'Continuing', 'AU', 'GA', 'TGA', 'I', 'RRA', //
];

const _sems = ['1 - 1', '1 - 2', '2 - 1', '2 - 2'];

Course _c(String id, String sem, int g, [double cr = 3, String el = 'CDC']) =>
    Course(
      title: '',
      id: id,
      credits: cr,
      grade1: g,
      grade2: g,
      discipline: 'B3',
      sem: sem,
      elective: el,
    );

GpaTally _cum(List<Course> cs, {Set<String> leaveOut = const {}}) =>
    cumulativeTally(
      cs,
      discipline: 'B3',
      profile: Profile.actual,
      leaveOut: leaveOut,
    );

GpaTally _sem(List<Course> cs, String sem) =>
    semesterTally(cs, sem: sem, discipline: 'B3', profile: Profile.actual);

List<({String sem, GpaTally term, GpaTally running})> _prog(List<Course> cs) =>
    progression(
      cs,
      semesters: _sems,
      discipline: 'B3',
      profile: Profile.actual,
    );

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
      _c('V', '1 - 1', reversegradecalc('AU')),
    ], Profile.actual);
    expect(b.points, a.points);
    expect(b.gradedCredits, a.gradedCredits);
    expect(b.shownCredits, 12);
    expect(b.gpa, a.gpa);
  });

  group('repeats', () {
    test('E in 1-1, B in 2-1: only the B, everywhere', () {
      final cs = [_c('X', '1 - 1', 2), _c('X', '2 - 1', 8)];
      final c = _cum(cs);
      expect(c.points, 24.0);
      expect(c.gradedCredits, 3.0);
      expect(c.shownCredits, 3.0);
      expect(_sem(cs, '1 - 1').shownCredits, 0.0);
      expect(_sem(cs, '2 - 1').points, 24.0);
      final p = _prog(cs);
      expect(p.map((e) => e.sem), ['2 - 1']);
      expect(p.single.running.gpa, 8.0);
    });

    test('1-1 point leaves the E out; a tab with the later sems left out', () {
      final cs = [
        _c('X', '1 - 1', 2),
        _c('Y', '1 - 1', 10),
        _c('X', '2 - 1', 8),
      ];
      final p = _prog(cs);
      expect(p[0].sem, '1 - 1');
      expect(p[0].term.points, 30.0);
      expect(p[0].running.gpa, 10.0);
      expect(p[1].running.points, 54.0);
      expect(p[1].running.gradedCredits, 6.0);
      expect(
        _cum(cs, leaveOut: {'1 - 2', '2 - 1', '2 - 2'}).points,
        p[0].running.points,
      );
      expect(_cum(cs, leaveOut: {'1 - 2', '2 - 1', '2 - 2'}).gpa, 10.0);
    });

    test('a later NC, W, RC, CLR or ONG leaves the E counting', () {
      for (final g in [
        GradeCode.nc,
        GradeCode.w,
        GradeCode.rc,
        GradeCode.clr,
        GradeCode.ongoing,
      ]) {
        final cs = [_c('X', '1 - 1', 2), _c('X', '2 - 1', g)];
        expect(_cum(cs).points, 6.0, reason: '$g');
        expect(_cum(cs).shownCredits, 3.0, reason: '$g');
        expect(_sem(cs, '1 - 1').points, 6.0, reason: '$g');
        expect(_prog(cs).single.running.points, 6.0, reason: '$g');
      }
    });

    test('E then GA: the E counts, the course once', () {
      final cs = [
        _c('X', '1 - 1', 2),
        _c('X', '2 - 1', reversegradecalc('GA')),
      ];
      expect(_cum(cs).points, 6.0);
      expect(_cum(cs).shownCredits, 3.0);
      expect(_sem(cs, '1 - 1').shownCredits, 3.0);
    });

    test('U then S: shown credits count the course once', () {
      final cs = [
        _c('X', '1 - 1', reversegradecalc('U')),
        _c('X', '2 - 1', reversegradecalc('S')),
      ];
      expect(_cum(cs).shownCredits, 3.0);
      expect(_sem(cs, '1 - 1').shownCredits, 0.0);
      expect(_sem(cs, '2 - 1').shownCredits, 3.0);
    });

    test('three attempts: only the latest letter counts', () {
      final cs = [
        _c('X', '1 - 1', 2),
        _c('X', '1 - 2', 6),
        _c('X', '2 - 1', 9),
        _c('X', '2 - 2', GradeCode.nc),
      ];
      expect(_cum(cs).points, 27.0);
      expect(_cum(cs).gradedCredits, 3.0);
    });

    test('two attempts in the same semester both count', () {
      final cs = [_c('X', '1 - 1', 2), _c('X', '1 - 1', 8)];
      expect(_cum(cs).points, 30.0);
      expect(_cum(cs).gradedCredits, 6.0);
    });

    test('an empty id is never grouped', () {
      final cs = [_c('', '1 - 1', 2), _c('', '2 - 1', 8)];
      expect(_cum(cs).points, 30.0);
      expect(_cum(cs).shownCredits, 6.0);
    });

    test('no repeats: figures are the plain sums, in order', () {
      final cs = [
        _c('A', '1 - 1', 10),
        _c('B', '1 - 1', 6, 4),
        _c('C', '1 - 2', GradeCode.gd),
        _c('D', '2 - 1', GradeCode.nc),
        _c('E', '2 - 1', 8, 2.5),
        _c('F', '2 - 2', reversegradecalc('Good')),
      ];
      expect(latestAttempts(cs, Profile.actual, _sems), cs);
      expect(_cum(cs).points, tally(cs, Profile.actual).points);
      expect(_cum(cs).gpa, tally(cs, Profile.actual).gpa);
      var run = GpaTally.empty;
      for (final p in _prog(cs)) {
        run += tally(cs.where((c) => c.sem == p.sem), Profile.actual);
        expect(p.term.points, _sem(cs, p.sem).points);
        expect(p.running.points, run.points);
        expect(p.running.gpa, run.gpa);
      }
    });
  });

  group('configured grades count like GD', () {
    final good = reversegradecalc('Good');
    final au = reversegradecalc('AU');

    test('degree audit: countsTowardDegree and the totals', () {
      expect(countsTowardDegree(_c('X', '1 - 1', good)), isTrue);
      expect(countsTowardDegree(_c('X', '1 - 1', au)), isFalse);
      expect(
        degreeAudit([_c('CS F111', '1 - 1', good, 4)], 'B3').totalCredits,
        4.0,
      );
      expect(
        degreeAudit([_c('CS F111', '1 - 1', au, 4)], 'B3').totalCredits,
        0.0,
      );
    });

    test('minor progress: Good passes a slot, AU does not', () {
      final m = minorNamed('Data Science')!;
      Course c(int g) => _c('BITS F464', '3 - 1', g, 3, 'Open Elective');
      expect(
        minorProgress(m, [c(good)], '--A7').core[0].state,
        MinorState.done,
      );
      expect(
        minorProgress(m, [c(au)], '--A7').core[0].state,
        MinorState.missing,
      );
    });

    test('forecast: a later Good covers an NC, AU does not', () {
      List<String> out(int g) =>
          outstandingCourses([
            _c('CS F111', '1 - 1', GradeCode.nc),
            _c('CS F111', '2 - 1', g),
          ], 'B3').map((c) => c.id).toList();
      expect(out(good), isEmpty);
      expect(out(au), ['CS F111']);
    });
  });

  test('degree audit: E then Ongoing adds the credits once', () {
    final a = degreeAudit([
      _c('CS F111', '1 - 1', 2, 4),
      _c('CS F111', '2 - 1', GradeCode.ongoing, 4),
    ], 'B3');
    expect(a.totalCredits, 4.0);
    expect(a.ongoingCredits, 0.0);
  });
}

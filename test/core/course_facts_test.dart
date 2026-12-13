import 'package:cgpa_calculator/core/course/facts.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart' show OccKind;
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter_test/flutter_test.dart';

const _tt = TtCourse(
  id: 'X',
  title: 'Timetable title',
  credits: 3,
  mid: TtExam('2026-10-05', 540, 630),
  compre: TtExam('2026-12-10', 540, 720),
);

Evaluative _e(String name, String? date) => Evaluative(
  courseId: 'X',
  name: name,
  weight: 0,
  parts: [EvalPart(name: '', outOf: 0, date: date)],
);

Offering _off(String? midDate) => Offering(
  courseId: 'X',
  campus: 'goa',
  term: '2026-27-1',
  updatedAt: 1,
  components: [
    OfferedComponent(
      id: 'm',
      name: 'Mid Semester',
      weight: 30,
      parts: [OfferedPart(name: '', outOf: 30, date: midDate)],
    ),
  ],
);

void main() {
  test('the timetable alone answers when nobody else has', () {
    final f = factsOf(tt: _tt);
    expect(f.title, 'Timetable title');
    expect(f.credits, 3);
    final m = f.examOf(OccKind.midsem)!;
    expect(
      (m.date, m.source, m.start, m.end),
      ('2026-10-05', FactSource.timetable, 540, 630),
    );
  });

  test('the catalogue row names the course', () {
    final row = Course(
      title: 'Catalogue title',
      sem: '1 - 1',
      id: 'X',
      grade1: GradeCode.ongoing,
      grade2: GradeCode.ongoing,
      discipline: 'A7',
      credits: 4,
      elective: '',
    );
    final f = factsOf(row: row, tt: _tt);
    expect((f.title, f.credits), ('Catalogue title', 4));
  });

  test('the offering beats the timetable, the student beats both', () {
    var f = factsOf(tt: _tt, off: _off('2026-10-08'));
    expect(f.examOf(OccKind.midsem)!.date, '2026-10-08');
    expect(f.examOf(OccKind.midsem)!.source, FactSource.offering);
    expect(
      f.examOf(OccKind.midsem)!.start,
      isNull,
    ); // the timetable's time is for its own date
    expect(f.examOf(OccKind.compre)!.source, FactSource.timetable);

    f = factsOf(
      tt: _tt,
      off: _off('2026-10-08'),
      mine: [_e('Mid Semester', '2026-10-09')],
    );
    expect(f.examOf(OccKind.midsem)!.date, '2026-10-09');
    expect(f.examOf(OccKind.midsem)!.source, FactSource.student);
  });

  test(
    'a date copied from the timetable or the offering is not the student\'s',
    () {
      var f = factsOf(tt: _tt, mine: [_e('Midsem', '2026-10-05')]);
      expect(f.examOf(OccKind.midsem)!.source, FactSource.timetable);
      expect(f.examOf(OccKind.midsem)!.start, 540);
      f = factsOf(
        tt: _tt,
        off: _off('2026-10-08'),
        mine: [_e('Midsem', '2026-10-08')],
      );
      expect(f.examOf(OccKind.midsem)!.source, FactSource.offering);
    },
  );

  test('no source dates it: null', () {
    expect(factsOf().examOf(OccKind.compre), isNull);
  });
}

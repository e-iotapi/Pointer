import 'package:cgpa_calculator/core/grading/average_sources.dart';
import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const off = Offering(
    courseId: 'CS F372',
    campus: 'goa',
    term: '2026-27-1',
    updatedAt: 10,
    courseAverage: 9.8,
    components: [
      OfferedComponent(
        id: 'mid',
        name: 'Mid Semester',
        weight: 30,
        average: 13.9,
        parts: [OfferedPart(name: '', outOf: 25)],
      ),
      OfferedComponent(
        id: 'ka',
        name: 'Kernel Assignments',
        weight: 20,
        parts: [
          OfferedPart(name: 'CPU', outOf: 10, average: 7.4),
          OfferedPart(name: 'Mem', outOf: 10),
        ],
      ),
    ],
  );

  Evaluative eval(String id, List<EvalPart> parts, {double? average}) =>
      Evaluative(
        courseId: 'CS F372',
        name: id,
        weight: 10,
        parts: parts,
        average: average,
        sourceId: id,
      );

  test('yours, then official, then from parts — at each level', () {
    expect(courseAverageOf(9.8, off, {})!.source, AverageSource.official);
    final typed = courseAverageOf(10.2, off, {courseAverageGranule: 10})!;
    expect(typed.source, AverageSource.yours);
    expect(sourceLine(typed), 'You typed this; the official 9.80 is not used');
    expect(courseAverageOf(null, off, {}), isNull);

    final mid = eval('mid', [EvalPart(name: '', outOf: 25)], average: 13.9);
    expect(componentAverageOf(mid, off, {})!.source, AverageSource.official);

    final ka = eval('ka', [
      EvalPart(name: 'CPU', outOf: 10, average: 7.4),
      EvalPart(name: 'Mem', outOf: 10, average: 4.7),
    ]);
    final k = componentAverageOf(ka, off, {})!;
    expect(k.source, AverageSource.fromParts);
    expect(k.value, closeTo(12.1, 1e-9));
    expect(partAverageOf(ka, 0, off, {})!.source, AverageSource.official);
    expect(partAverageOf(ka, 1, off, {})!.source, AverageSource.yours);
  });

  test('a changed average names the granule to detach', () {
    final before = eval('ka', [
      EvalPart(name: 'CPU', outOf: 10, average: 7.4),
    ], average: 12);
    final after = eval('ka', [
      EvalPart(name: 'CPU', outOf: 10, average: 8),
    ], average: 12);
    expect(averageChanges(before, after).keys, [partAverageGranule('ka', 0)]);
    expect(averageChanges(before, before), isEmpty);
  });

  group('course average from the components', () {
    Evaluative ev(double w, List<EvalPart> parts, {double? average}) =>
        Evaluative(courseId: 'C', name: 'x', weight: w, parts: parts)
          ..average = average;
    EvalPart pt(double outOf, [double? avg]) =>
        EvalPart(name: '', outOf: outOf, average: avg);
    const bare = Offering(
      courseId: 'C',
      campus: 'goa',
      term: 't',
      updatedAt: 1,
      components: [],
    );

    test('two quizzes of 5/10 under weight 10 give 5 of 10', () {
      final a =
          courseAverageOf(null, bare, {}, [
            ev(10, [pt(10, 5), pt(10, 5)]),
          ])!;
      expect(a.value, closeTo(5, 1e-9));
      expect(a.source, AverageSource.fromParts);
      expect(
        derivedCourseAverage([
          ev(10, [pt(10, 5), pt(10, 5)]),
        ])!.weight,
        10,
      );
      expect(
        sourceLine(a, parts: 1, noun: 'component'),
        'Worked out from the 1 component averages',
      );
    });

    test('components of different weights add up by weight', () {
      final d =
          derivedCourseAverage([
            ev(10, [pt(10, 5)]),
            ev(30, [pt(25, 20)]),
          ])!;
      expect(d.value, closeTo(5 + 24, 1e-9));
      expect(d.weight, 40);
    });

    test('a typed component average sits next to a derived one', () {
      final d =
          derivedCourseAverage([
            ev(10, [pt(10), pt(10)], average: 10),
            ev(20, [pt(10, 5), pt(10)]),
          ])!;
      expect(d.value, closeTo(5 + 10, 1e-9));
      expect(d.weight, 30);
    });

    test('no averages at all gives null', () {
      expect(
        courseAverageOf(null, bare, {}, [
          ev(10, [pt(10)]),
        ]),
        isNull,
      );
    });

    test('a typed course average wins and shows x factor', () {
      final a =
          courseAverageOf(7, bare, {}, [
            ev(10, [pt(10, 5)]),
          ], 1.2)!;
      expect(a.value, closeTo(8.4, 1e-9));
      expect(a.source, AverageSource.yours);
      expect(courseAverageOf(7, bare, {})!.value, 7);
      final o = Offering(
        courseId: 'C',
        campus: 'goa',
        term: 't',
        updatedAt: 1,
        components: const [],
        courseAverage: 10,
      );
      final t =
          courseAverageOf(7, o, {courseAverageGranule: 10}, const [], 1.2)!;
      expect(sourceLine(t), 'You typed this; the official 12 is not used');
    });

    test('an official 91 of 120 (stored 75.83 units) shows out of 100', () {
      final o = Offering(
        courseId: 'C',
        campus: 'goa',
        term: 't',
        updatedAt: 1,
        components: const [],
        courseAverage: 91 * 100 / 120,
      );
      final a = courseAverageOf(o.courseAverage, o, {}, const [], 1)!;
      expect(a.value, closeTo(75.83, 0.005));
      expect(a.source, AverageSource.official);
      expect(
        courseAverageOf(o.courseAverage, o, {}, const [], 1.2)!.value,
        closeTo(91, 1e-9),
      );
    });
  });
}

import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/marks/marks_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Evaluative _e(String name, double w, {String? src}) => Evaluative(
  courseId: 'CS F111',
  name: name,
  weight: w,
  parts: const [],
  sourceId: src,
);

Offering _off({bool weighted = true}) => Offering(
  courseId: 'CS F111',
  campus: 'goa',
  term: '2026-27-1',
  updatedAt: 100,
  weighted: weighted,
  components: const [
    OfferedComponent(id: 'mid', name: 'Mid Semester', weight: 35, parts: []),
  ],
);

void main() {
  final m = MarksController(
    Course(
      id: 'CS F111',
      title: 'x',
      credits: 4,
      sem: '1 - 1',
      discipline: 'A7',
      elective: 'CDC',
      grade1: 0,
      grade2: 0,
    ),
  );
  final mid = _e('Mid Semester', 30, src: 'mid');

  test('nothing detached: nothing is yours or changed', () {
    final d = m.divergence(_off(), [('k', mid)], {});
    expect(d.yours, isEmpty);
    expect(d.changed, isEmpty);
  });

  test('a detached component is yours; stale when older than the official', () {
    final d = m.divergence(_off(), [('k', mid)], {componentGranule('mid'): 50});
    expect(d.yours.keys, ['Mid Semester']);
    expect(d.changed, ['Mid Semester']);
    final fresh = m.divergence(
      _off(),
      [('k', mid)],
      {componentGranule('mid'): 100},
    );
    expect(fresh.changed, isEmpty);
  });

  test('the scale and the course average are named', () {
    final d = m.divergence(_off(), [], {
      outOfGranule: 1,
      courseAverageGranule: 1,
    });
    expect(d.yours.keys, ['scale', 'course average']);
    expect(d.changed, ['scale', 'course average']);
  });

  test('tag: none without an offering, NOT OFFICIAL, YOURS', () {
    expect(m.tag(null, {}, mid), isNull);
    expect(m.tag(_off(), {}, mid), isNull);
    expect(m.tag(_off(), {componentGranule('mid'): 1}, mid), 'YOURS');
    expect(m.tag(_off(), {}, _e('Quiz', 5, src: 'gone')), 'NOT OFFICIAL');
    expect(m.tag(_off(), {}, _e('Mine', 5)), isNull);
  });

  test('changedBody says the new weight, or just that it changed', () {
    expect(
      m.changedBody(_off(), [('k', mid)], ['Mid Semester']),
      'The official Mid Semester is now 35%. Yours stays at 30% until you '
      'choose.',
    );
    expect(
      m.changedBody(_off(weighted: false), [('k', mid)], ['Mid Semester']),
      contains('35 marks'),
    );
    expect(
      m.changedBody(_off(), [], ['scale']),
      'The official scale changed. Yours stays as it is until you choose.',
    );
  });

  test('officialFor follows the official one until the student detaches', () {
    expect(m.officialFor(_off(), {}, mid), isNotNull);
    expect(m.officialFor(_off(), {componentGranule('mid'): 1}, mid), isNull);
    expect(m.officialFor(null, {}, mid), isNull);
  });

  test('versus bar: shares clamp to 0..1, none when nothing is graded', () {
    expect(MarksController.versus(15, 30, 60), (0.25, 0.5));
    expect(MarksController.versus(90, 120, 60), (1.0, 1.0));
    expect(MarksController.versus(1, 1, 0), isNull);
  });
}

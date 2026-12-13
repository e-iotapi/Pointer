import 'dart:io';

import 'package:cgpa_calculator/core/grading/exam_facts.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/exam_facts.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';
import 'package:cgpa_calculator/core/storage/overrides.dart';
import 'package:cgpa_calculator/core/timetable/occurrences.dart' show OccKind;
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _id = 'CS F111';

TtCourse _tt({String? mid = '2026-10-05', String? compre = '2026-12-10'}) =>
    TtCourse(
      id: _id,
      title: 'Computer Programming',
      mid: mid == null ? null : TtExam(mid, 540, 630),
      compre: compre == null ? null : TtExam(compre, 540, 720, slot: 'FN'),
    );

Evaluative _e(
  String name, {
  String? date,
  String? source,
  double weight = 0,
  List<EvalPart>? parts,
}) => Evaluative(
  courseId: _id,
  name: name,
  weight: weight,
  sourceId: source,
  parts: parts ?? [EvalPart(name: '', outOf: 0, date: date)],
);

ExamPlan _plan(
  List<(String, Evaluative)> mine, {
  TtCourse? tt,
  Map<String, String> marker = const {},
  Map<String, int> detached = const {},
  Set<OccKind> restore = const {},
}) => planExamFacts(
  courseId: _id,
  mine: mine,
  tt: tt ?? _tt(),
  marker: marker,
  detached: detached,
  restore: restore,
);

void main() {
  group('plan', () {
    test('adds both exams when the course has no such component', () {
      final p = _plan([('q', _e('Quiz 1'))]);
      expect(p.add.map((e) => e.name), ['Midsem', 'Compre']);
      for (final e in p.add) {
        expect(e.weight, 0);
        expect(e.sourceId, isNull); // never tt:*, the stable app would drop it
        expect(e.parts.single.name, '');
      }
      expect(p.add.map((e) => e.parts.single.date), [
        '2026-10-05',
        '2026-12-10',
      ]);
      expect(p.marker, {'mid': '2026-10-05', 'compre': '2026-12-10'});
    });

    test('only the exams the timetable has', () {
      final p = _plan([], tt: _tt(mid: null));
      expect(p.add.map((e) => e.name), ['Compre']);
    });

    test('fills an empty seeded placeholder', () {
      final p = _plan([('m', _e('Midsem')), ('c', _e('Compre'))]);
      expect(p.add, isEmpty);
      expect(p.save['m']!.parts.single.date, '2026-10-05');
      expect(p.save['c']!.parts.single.date, '2026-12-10');
    });

    test('"Mid Semester Exam" is the midsem', () {
      final p = _plan([('m', _e('Mid Semester Exam'))], tt: _tt(compre: null));
      expect(p.save['m']!.parts.single.date, '2026-10-05');
      expect(p.add, isEmpty);
    });

    test('does not touch a date a CR or the student set', () {
      final p = _plan([
        ('m', _e('Midsem', date: '2026-10-07', source: 'mid')),
        ('c', _e('Compre', date: '2026-12-12')),
      ]);
      expect(p.isEmpty, isTrue);
      expect(p.marker, isEmpty);
    });

    test(
      'a student edit detaches: the date stays when the timetable moves',
      () {
        final marker = {'mid': '2026-10-05'};
        // The student moved the date away from what was written.
        final p = _plan(
          [('m', _e('Midsem', date: '2026-10-09'))],
          tt: _tt(mid: '2026-10-06'),
          marker: marker,
        );
        expect(p.save, isEmpty);
      },
    );

    test('a cleared date stays cleared; a deleted component stays gone', () {
      final marker = {'mid': '2026-10-05', 'compre': '2026-12-10'};
      final p = _plan([('m', _e('Midsem'))], marker: marker);
      expect(p.isEmpty, isTrue);
    });

    test('repeated apply is a no-op', () {
      final first = _plan([('m', _e('Midsem'))], tt: _tt(compre: null));
      final saved = first.save['m']!;
      final again = _plan(
        [('m', saved)],
        tt: _tt(compre: null),
        marker: first.marker,
      );
      expect(again.isEmpty, isTrue);
      expect(again.marker, first.marker);
    });

    test('a compre date change moves the date we wrote', () {
      final marker = {'compre': '2026-12-10'};
      final p = _plan(
        [('c', _e('Compre', date: '2026-12-10'))],
        tt: _tt(mid: null, compre: '2026-12-14'),
        marker: marker,
      );
      expect(p.save['c']!.parts.single.date, '2026-12-14');
      expect(p.marker['compre'], '2026-12-14');
    });

    test(
      'a published part: empty is filled, a student-detached one is not',
      () {
        final open = _plan([('m', _e('Mid Semester', source: 'mid'))]);
        expect(open.save['m']!.parts.single.date, '2026-10-05');
        final mine = _plan(
          [('m', _e('Mid Semester', source: 'mid'))],
          detached: {componentGranule('mid'): 1},
        );
        expect(mine.save, isEmpty);
      },
    );

    test('an offering placeholder removal restores the component', () {
      final marker = {'mid': '2026-10-05'};
      final p = _plan(
        [],
        tt: _tt(compre: null),
        marker: marker,
        restore: {OccKind.midsem},
      );
      expect(p.add.single.name, 'Midsem');
    });

    test('a component with two parts is left alone', () {
      final two = _e(
        'Midsem',
        parts: [EvalPart(name: 'A', outOf: 10), EvalPart(name: 'B', outOf: 10)],
      );
      final p = _plan([('m', two)], tt: _tt(compre: null));
      expect(p.isEmpty, isTrue);
    });
  });

  group('adopting an auto-dated component', () {
    test('a CR scheme adopts it without detaching', () {
      final mine = _e('Midsem', date: '2026-10-05', weight: 30);
      final off = Offering(
        courseId: _id,
        campus: 'goa',
        term: '2026-27-1',
        updatedAt: 1,
        components: [
          OfferedComponent(
            id: 'mid',
            name: 'Mid Semester',
            weight: 30,
            parts: [OfferedPart(name: '', outOf: 0)],
          ),
        ],
      );
      SchemeUpdate run(Map<String, String> applied) => applyOffering(
        courseId: _id,
        mine: [('k', mine)],
        config: null,
        off: off,
        detached: const {},
        seen: true,
        applied: applied,
      );
      expect(run({}).detach, isNotEmpty); // a date of the student's own
      final u = run({'mid': '2026-10-05'});
      expect(u.detach, isEmpty);
      expect(u.save['k']!.sourceId, 'mid');
    });
  });

  group('stored', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('examfacts');
      Hive.init(dir.path);
      registerMarksAdapters();
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      await Hive.openBox('settingsBox');
      await Hive.openBox(marksBoxName);
      await Hive.openBox<Course>(coursesBoxName);
      await Hive.box<Course>(coursesBoxName).put(
        _id,
        Course(
          title: 'Computer Programming',
          sem: '3 - 1', // batch 24: 2026-27-1
          id: _id,
          grade1: GradeCode.ongoing,
          grade2: GradeCode.ongoing,
          discipline: 'A7',
          credits: 4,
          elective: '',
        ),
      );
      await openOfferings();
    });
    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    Timetable table(String mid) => Timetable(
      campus: 'goa',
      sem: '2026-27-1',
      publishedAt: 1,
      marker: 1,
      courses: {_id: _tt(mid: mid)},
    );
    String? dateOf(String name) =>
        evaluativesFor(
          _id,
        ).firstWhere((e) => e.$2.name == name).$2.parts.single.date;

    test(
      'a seeded course gets dates, a moved exam moves them, an edit stops it',
      () async {
        await seedDefaultComponents(_id, 'Computer Programming');
        await applyExamFacts(table('2026-10-05'));
        expect(dateOf('Midsem'), '2026-10-05');
        expect(dateOf('Compre'), '2026-12-10');
        final n = evaluativesFor(_id).length;
        await applyExamFacts(table('2026-10-05'));
        expect(evaluativesFor(_id), hasLength(n));

        await applyExamFacts(table('2026-10-06'));
        expect(dateOf('Midsem'), '2026-10-06');

        final (k, e) = evaluativesFor(
          _id,
        ).firstWhere((e) => e.$2.name == 'Midsem');
        e.parts.single.date = '2026-10-20';
        await saveEvaluative(e, key: k);
        await applyExamFacts(table('2026-10-07'));
        expect(dateOf('Midsem'), '2026-10-20');
      },
    );

    test('a scheme refresh does not wipe the dates', () async {
      await seedDefaultComponents(_id, 'Computer Programming');
      await applyExamFacts(table('2026-10-05'));
      final off = Offering(
        courseId: _id,
        campus: 'goa',
        term: '2026-27-1',
        updatedAt: 5,
        components: [
          OfferedComponent(
            id: 'q',
            name: 'Quiz',
            weight: 100,
            parts: [OfferedPart(name: '', outOf: 10)],
          ),
        ],
      );
      await applyOfficial(_id, off);
      expect(dateOf('Midsem'), '2026-10-05');
      expect(dateOf('Compre'), '2026-12-10');
      expect(detachedFor(_id), isEmpty);
      await applyOfficial(_id, off);
      expect(
        evaluativesFor(_id).where((e) => e.$2.name == 'Midsem'),
        hasLength(1),
      );
    });

    test(
      'a CR date reaches the part and the timetable does not undo it',
      () async {
        await seedDefaultComponents(_id, 'Computer Programming');
        await applyExamFacts(table('2026-10-05'));
        final off = Offering(
          courseId: _id,
          campus: 'goa',
          term: '2026-27-1',
          updatedAt: 5,
          components: [
            OfferedComponent(
              id: 'mid',
              name: 'Mid Semester',
              weight: 30,
              parts: [OfferedPart(name: '', outOf: 30, date: '2026-10-08')],
            ),
          ],
        );
        await applyOfficial(_id, off);
        expect(dateOf('Mid Semester'), '2026-10-08');
        await applyExamFacts(table('2026-10-06'));
        expect(dateOf('Mid Semester'), '2026-10-08');
      },
    );
  });
}

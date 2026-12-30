// Beta and stable share one origin, so each opens boxes the other wrote
// (debt: BETA-01). The layouts here are frozen copies of what released builds
// wrote: if one fails, change the adapter, not the test.
import 'dart:io';
import 'dart:typed_data';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
// Records in older layouts have to be written by hand.
// ignore: implementation_imports
import 'package:hive_ce/src/binary/binary_reader_impl.dart';
// ignore: implementation_imports
import 'package:hive_ce/src/binary/binary_writer_impl.dart';

final _registry = Hive as TypeRegistry;

Uint8List _bytes(void Function(BinaryWriter w) write) {
  final w = BinaryWriterImpl(_registry);
  write(w);
  return w.toBytes();
}

T _read<T>(TypeAdapter<T> adapter, Uint8List bytes) =>
    adapter.read(BinaryReaderImpl(bytes, _registry));

Uint8List _written<T>(TypeAdapter<T> adapter, T value) =>
    _bytes((w) => adapter.write(w, value));

/// A Course record holding exactly [fields], by field number.
Uint8List _courseRecord(Map<int, Object?> fields) => _bytes((w) {
  w.writeByte(fields.length);
  for (final MapEntry(:key, :value) in fields.entries) {
    w
      ..writeByte(key)
      ..write(value);
  }
});

/// The first released Course: eight fields, whole-number credits.
const _courseV1 = <int, Object?>{
  0: 'Operating Systems',
  1: 'CS F372',
  2: 3,
  3: 9,
  4: -2,
  5: 'B3A7',
  6: '3 - 1',
  7: 'DEL',
};

List<Object?> _courseFields(Course c) => [
  c.title,
  c.id,
  c.credits,
  c.grade1,
  c.grade2,
  c.discipline,
  c.sem,
  c.elective,
  c.more,
];

/// The first released Evaluative: it ends after countBest.
void _evaluativeV1(BinaryWriter w) =>
    w
      ..writeString('CS F372')
      ..writeString('Quiz')
      ..writeDouble(10)
      ..writeList([
        EvalPart(name: 'Q1', marks: 7.5, outOf: 10, date: '2026-09-26'),
        EvalPart(name: 'Q2', outOf: 10),
      ])
      ..writeInt(1);

Evaluative _evaluative() => Evaluative(
  courseId: 'CS F372',
  name: 'Quiz',
  weight: 10,
  parts: [
    EvalPart(
      name: 'Q1',
      marks: 7.5,
      outOf: 10,
      date: '2026-09-26',
      average: 6.5,
    ),
    EvalPart(name: 'Q2', outOf: 10),
  ],
  countBest: 1,
  average: 12.25,
  sourceId: 'comp-1',
  seeded: true,
);

void main() {
  setUpAll(() {
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
  });

  group('Course', () {
    test('a first-release record reads, with later fields defaulted', () {
      final c = _read(CourseAdapter(), _courseRecord(_courseV1));
      expect(_courseFields(c), [
        'Operating Systems',
        'CS F372',
        3.0,
        9,
        -2,
        'B3A7',
        '3 - 1',
        'DEL',
        isEmpty,
      ]);
      expect(c.gradeFor(3), -2);
    });

    test('a record with no category reads as a CDC', () {
      final c = _read(
        CourseAdapter(),
        _courseRecord({..._courseV1}..remove(7)),
      );
      expect(c.elective, 'CDC');
    });

    test('a field added by a newer build is ignored', () {
      final c = _read(
        CourseAdapter(),
        _courseRecord({..._courseV1, 9: 'from a newer build'}),
      );
      expect(c.id, 'CS F372');
    });

    test('a round trip keeps every field, under its permanent number', () {
      final c = Course(
        title: 'Lab',
        id: 'PHY F110',
        credits: 1.5,
        grade1: 10,
        grade2: 8,
        discipline: 'A7',
        sem: '1 - 2',
        elective: 'HUEL',
        more: {3: 7, 5: 6},
      );
      final bytes = _written(CourseAdapter(), c);
      expect(_courseFields(_read(CourseAdapter(), bytes)), _courseFields(c));
      expect(
        bytes,
        _courseRecord({
          0: 'Lab',
          1: 'PHY F110',
          2: 1.5,
          3: 10,
          4: 8,
          5: 'A7',
          6: '1 - 2',
          7: 'HUEL',
          8: {3: 7, 5: 6},
        }),
      );
    });
  });

  group('marks', () {
    test('a first-release evaluative reads, with later fields defaulted', () {
      final e = _read(EvaluativeAdapter(), _bytes(_evaluativeV1));
      expect(e.toJson(), {
        't': 'eval',
        'c': 'CS F372',
        'n': 'Quiz',
        'w': 10.0,
        'p': [
          {'n': 'Q1', 'm': 7.5, 'o': 10.0, 'd': '2026-09-26'},
          {'n': 'Q2', 'm': null, 'o': 10.0, 'd': null},
        ],
        'b': 1,
      });
      expect((e.average, e.sourceId, e.seeded), (null, null, false));
    });

    test('an evaluative from before the published link reads', () {
      final e = _read(
        EvaluativeAdapter(),
        _bytes((w) {
          _evaluativeV1(w);
          w
            ..write(12.25)
            ..writeList([6.5, null]);
        }),
      );
      expect(e.average, 12.25);
      expect(e.parts.map((p) => p.average), [6.5, null]);
      expect((e.sourceId, e.seeded), (null, false));
    });

    test('an evaluative round trip keeps every field', () {
      final back = _read(
        EvaluativeAdapter(),
        _written(EvaluativeAdapter(), _evaluative()),
      );
      expect(back.toJson(), _evaluative().toJson());
    });

    test('an older build can read an evaluative this one writes', () {
      // Fields are read in order, so new ones may only follow the old ones.
      final v1 = _bytes(_evaluativeV1);
      final now = _written(EvaluativeAdapter(), _evaluative());
      expect(now.sublist(0, v1.length), v1);
    });

    test('a part keeps exactly its first layout', () {
      // Parts sit back to back in a list with no length: a field added even at
      // the end makes an older build misread every part after the first.
      final p = EvalPart(name: 'Q1', marks: 7.5, outOf: 10, date: '2026-09-26');
      final v1 = _bytes(
        (w) =>
            w
              ..writeString('Q1')
              ..write(7.5)
              ..writeDouble(10)
              ..write('2026-09-26'),
      );
      expect(_written(EvalPartAdapter(), p), v1);
      expect(_read(EvalPartAdapter(), v1).toJson(), p.toJson());
    });

    test('a course config keeps its first layout, and round trips', () {
      final c = CourseConfig(
        courseId: 'CS F372',
        weighted: false,
        courseTotal: 300,
        displayOutOf: 50,
        classAverage: 23.8,
      );
      final v1 = _bytes(
        (w) =>
            w
              ..writeString('CS F372')
              ..writeBool(false)
              ..writeDouble(300)
              ..writeDouble(50)
              ..write(23.8),
      );
      final now = _written(CourseConfigAdapter(), c);
      expect(now.sublist(0, v1.length), v1);
      expect(_read(CourseConfigAdapter(), v1).toJson(), c.toJson());
      expect(_read(CourseConfigAdapter(), now).toJson(), c.toJson());
    });
  });

  test('all of them survive a real box being closed and reopened', () async {
    final dir = await Directory.systemTemp.createTemp('hive_compat');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    var box = await Hive.openBox('compat');
    final course = _read(CourseAdapter(), _courseRecord(_courseV1));
    await box.putAll({
      'course': course,
      'eval': _evaluative(),
      'config': CourseConfig(courseId: 'CS F372', classAverage: 23.8),
    });
    await box.close();
    box = await Hive.openBox('compat');
    expect(_courseFields(box.get('course') as Course), _courseFields(course));
    expect((box.get('eval') as Evaluative).toJson(), _evaluative().toJson());
    expect((box.get('config') as CourseConfig).classAverage, 23.8);
  });
}

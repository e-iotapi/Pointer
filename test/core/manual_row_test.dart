import 'dart:convert';

import 'package:cgpa_calculator/core/timetable/manual_row.dart';
import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';
import 'package:flutter_test/flutter_test.dart';

const _row = ManualRow(
  course: 'AAA F111',
  title: 'ignored',
  type: 'T',
  no: 2,
  days: [2, 4],
  start: 540,
  end: 590,
);

void main() {
  test('parseClock reads 9:00 and 09.50, not 25:00', () {
    expect(parseClock('9:00'), 540);
    expect(parseClock(' 09.50 '), 590);
    expect(parseClock('25:00'), isNull);
    expect(parseClock('ten'), isNull);
  });

  test('mergeRows adds a section, replaces the same one, creates a course', () {
    final base = {
      'AAA F111': {
        't': 'Intro',
        'sec': [
          {
            'ty': 'T',
            'no': 2,
            'prof': ['old'],
            'slots': [],
          },
          {'ty': 'L', 'no': 1, 'prof': [], 'slots': []},
        ],
      },
    };
    final out = mergeRows(base, [
      _row,
      const ManualRow(
        course: 'ZZZ F1',
        title: 'New',
        type: 'L',
        no: 1,
        days: [1],
        start: 600,
        end: 650,
        room: 'F1',
        prof: 'P',
      ),
    ]);
    expect(((out['AAA F111'] as Map)['sec'] as List), hasLength(2));
    expect(((out['AAA F111'] as Map)['sec'] as List).last['prof'], isEmpty);
    expect((out['ZZZ F1'] as Map)['t'], 'New');
    expect(jsonEncode(base).contains('ZZZ'), isFalse); // the input is untouched
  });

  test('chunksFit refuses a chunk over the byte limit', () {
    expect(
      chunksFit([
        {
          'n': 0,
          'courses': {'a': 'x'},
        },
      ]),
      isTrue,
    );
    expect(
      chunksFit([
        {
          'n': 0,
          'courses': {'a': 'x' * ttChunkBytes},
        },
      ]),
      isFalse,
    );
  });

  test(
    'the reader returns bare course maps; TtExtract and pack wrap them {n, courses}',
    () async {
      final t = TimetableTool(
        call:
            (fn, args) async => jsonEncode({
              'ok': true,
              'chunks': [
                {'A 1': {}},
                {'B 1': {}},
              ],
            }),
      );
      final c = await t.pack({'A 1': {}, 'B 1': {}});
      expect(c.map((e) => e['n']), [0, 1]);
      expect((c[1]['courses'] as Map).keys, ['B 1']);
      final bad = TimetableTool(
        call: (_, _) async => '{"ok":false,"error":"boom"}',
      );
      expect(bad.pack({}), throwsA(isA<TtReadError>()));
    },
  );

  test('prof is split on commas, trimmed, empties dropped', () {
    final r = ManualRow(
      course: 'A',
      title: 't',
      type: 'L',
      no: 1,
      days: const [1],
      start: 540,
      end: 590,
      prof: ' X Y , ,Z ',
    );
    expect(r.section['prof'], ['X Y', 'Z']);
  });
}

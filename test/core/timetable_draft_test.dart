// TimetableDraft: edits to the live semester in memory (edit, remove, add), which chunks changed,
// and the chunk limit that triggers a re-pack.
import 'package:cgpa_calculator/core/timetable/manual_row.dart';
import 'package:cgpa_calculator/core/timetable/timetable_draft.dart';
import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _sec(
  String ty,
  int no, {
  String? room,
  List<String>? ids,
}) => {
  'ty': ty,
  'no': no,
  'prof': ['A Teacher', 'B Teacher'],
  if (ids != null) 'profIds': ids,
  'slots': [
    {'d': 1, 's': 540, 'e': 590},
    {'d': 3, 's': 540, 'e': 590},
  ],
  if (room != null) 'room': room,
  'extra': {'keep': 1},
};

TimetableDraft _draft() => TimetableDraft(
  {'v': 1, 'sem': '2026-1', 'chunks': 2},
  [
    {
      'n': 0,
      'courses': {
        'AAA F111': {
          't': 'Intro',
          'cr': 4,
          'sec': [
            _sec('L', 1, room: 'F101', ids: ['p1', 'p2']),
            _sec('T', 1),
          ],
        },
      },
    },
    {
      'n': 1,
      'courses': {
        'CCC F311': {
          't': 'Gadgets',
          'sec': [_sec('L', 1, room: 'G12')],
        },
      },
    },
  ],
);

ManualRow _row(
  String ty,
  int no, {
  String room = 'F101',
  String prof = 'A Teacher, B Teacher',
  List<int> days = const [1, 3],
}) => ManualRow(
  course: 'AAA F111',
  title: 'Intro',
  type: ty,
  no: no,
  days: days,
  start: 540,
  end: 590,
  room: room,
  prof: prof,
);

void main() {
  test(
    'a room edit changes only its section and chunk; unknown keys survive',
    () {
      final d = _draft();
      expect(d.count, 0);
      d.save(_row('L', 1, room: 'F202'), old: ('L', 1));
      expect(d.count, 1);
      expect(d.diff, (changed: 1, added: 0, removed: 0));
      expect(d.changed('AAA F111', 'L', 1), isTrue);
      expect(d.changed('AAA F111', 'T', 1), isFalse);
      expect(d.changedChunkIndexes, [0]);
      final s = (d.courses['AAA F111']!['sec'] as List).first as Map;
      expect(s['room'], 'F202');
      expect(s['extra'], {'keep': 1});
      expect(d.courses['AAA F111']!['cr'], 4);
    },
  );

  test('unchanged names keep profIds; changed names drop them', () {
    final d = _draft();
    d.save(_row('L', 1), old: ('L', 1));
    var s = (d.courses['AAA F111']!['sec'] as List).first as Map;
    expect(s['profIds'], ['p1', 'p2']);
    expect(s['prof'], ['A Teacher', 'B Teacher']);
    expect(d.count, 0);
    d.save(_row('L', 1, prof: 'C Teacher'), old: ('L', 1));
    s = (d.courses['AAA F111']!['sec'] as List).first as Map;
    expect(s['prof'], ['C Teacher']);
    expect(s.containsKey('profIds'), isFalse);
  });

  test('an empty room removes the key', () {
    final d = _draft()..save(_row('L', 1, room: ''), old: ('L', 1));
    expect(
      ((d.courses['AAA F111']!['sec'] as List).first as Map).containsKey(
        'room',
      ),
      isFalse,
    );
  });

  test('add and remove are counted; the last section of a course stays', () {
    final d = _draft();
    d.save(_row('P', 1, days: [2]));
    d.remove('AAA F111', 'T', 1);
    expect(d.diff, (changed: 0, added: 1, removed: 1));
    expect(d.changed('AAA F111', 'P', 1), isTrue);
    expect(d.canRemove('CCC F311'), isFalse);
    d.remove('CCC F311', 'L', 1);
    expect((d.courses['CCC F311']!['sec'] as List), hasLength(1));
    expect(d.changedChunkIndexes, [0]);
  });

  test('a clash with another section is refused', () {
    final d = _draft();
    expect(() => d.save(_row('T', 1), old: ('L', 1)), throwsStateError);
    expect(() => d.save(_row('L', 1)), throwsStateError);
    expect(d.count, 0);
  });

  test('moving back to the published value is no change; discard restores', () {
    final d = _draft();
    d.save(_row('L', 1, room: 'X'), old: ('L', 1));
    d.save(_row('L', 1), old: ('L', 1));
    expect(d.count, 0);
    d.save(_row('L', 1, room: 'X'), old: ('L', 1));
    d.discard();
    expect(d.count, 0);
    expect(d.changedChunkIndexes, isEmpty);
  });

  test('chunk limits: a big edit overflows the chunk and needs a re-pack', () {
    final d = _draft();
    expect(chunksFit(d.chunks), isTrue);
    d.save(_row('L', 1, prof: 'x' * ttChunkBytes), old: ('L', 1));
    expect(chunksFit(d.chunks), isFalse);
    // The untouched chunk stays within limits and unchanged.
    expect(d.changedChunkIndexes, [0]);
    d.adoptChunks([
      {'n': 0, 'courses': d.courses},
    ]);
    expect(d.changedChunkIndexes, [0]);
  });

  test(
    're-pack growth: changedChunkIndexes does not throw; removals are listed',
    () {
      final d = _draft();
      d.remove('AAA F111', 'T', 1);
      expect([for (final x in d.removedIn('AAA F111')) x['no']], [1]);
      expect(d.removedIn('CCC F311'), isEmpty);
      d.restore('AAA F111', 'T', 1);
      expect(d.removedIn('AAA F111'), isEmpty);
      d.adoptChunks([
        ...d.chunks,
        {'n': 2, 'courses': <String, dynamic>{}},
      ]);
      expect(d.changedChunkIndexes, [2]);
    },
  );

  test('mixed times are detected', () {
    expect(TimetableDraft.mixedTimes(_sec('L', 1)), isFalse);
    expect(
      TimetableDraft.mixedTimes({
        'slots': [
          {'d': 1, 's': 540, 'e': 590},
          {'d': 2, 's': 600, 'e': 650},
        ],
      }),
      isTrue,
    );
  });

  test(
    'an unpublished upload: edits count against the upload, others stay',
    () {
      final d = _draft();
      final other = d.chunks[1]['courses'].toString();
      final r = d.rowOf('AAA F111', d.courses['AAA F111']!['sec'][1] as Map);
      d.save(
        ManualRow(
          course: r.course,
          title: r.title,
          type: r.type,
          no: r.no,
          days: r.days,
          start: r.start,
          end: r.end,
          room: 'F9',
          prof: r.prof,
        ),
        old: ('T', 1),
      );
      expect(d.diff, (changed: 1, added: 0, removed: 0));
      expect(d.changedChunkIndexes, [0]);
      expect(d.chunks[1]['courses'].toString(), other);
      expect(d.allCourses['AAA F111']['sec'][1]['room'], 'F9');
      d.remove('AAA F111', 'T', 1);
      expect(d.diff.removed, 1);
      expect(
        d.canRemove('AAA F111'),
        isFalse,
      ); // the last section of a course stays
    },
  );
}

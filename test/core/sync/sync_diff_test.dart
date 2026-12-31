// What the restore dialog says a backup changes (lib/core/sync/sync_diff.dart).
import 'dart:convert';

import 'package:cgpa_calculator/core/sync/sync_diff.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _course(
  String id, {
  String sem = '1 - 1',
  int grade = 8,
  num credits = 3,
  Map<String, int>? more,
}) => {
  'id': id,
  'title': id,
  'credits': credits,
  'grade1': grade,
  'grade2': -2,
  'discipline': 'A7',
  'sem': sem,
  'elective': 'CDC',
  if (more != null) 'more': more,
};

Map<String, Object?> _eval(String course, String name, num? marks) => {
  't': 'eval',
  'c': course,
  'n': name,
  'w': 10,
  'p': [
    {'n': '', 'm': marks, 'o': 10},
  ],
};

String _snap({
  List<Map>? courses = const [],
  List<Map> offshoot = const [],
  List<Map> marks = const [],
  Map<String, Object?> settings = const {},
}) {
  List rows(List<Map> l) => [
    for (final (i, v) in l.indexed) [i, v],
  ];
  return jsonEncode({
    'format': 2,
    'settingsBox': [
      for (final e in settings.entries) [e.key, e.value],
    ],
    if (courses != null) 'coursesBox': rows(courses),
    'offshootBox': rows(offshoot),
    'marksBox': rows(marks),
  });
}

void main() {
  test(
    'the same data is no change, whatever its order, keys or number form',
    () {
      final a = _snap(
        courses: [
          _course('CS F111'),
          _course('MATH F111', more: {'3': 9, '4': 8}),
        ],
        marks: [_eval('CS F111', 'Quiz', 5), _eval('CS F111', 'Lab', 6)],
        settings: {
          'batch': 24,
          'overrides': {'x': 1, 'y': 2},
        },
      );
      final b = _snap(
        courses: [
          _course('MATH F111', credits: 3.0, more: {'4': 8, '3': 9}),
          _course('CS F111'),
        ],
        marks: [_eval('CS F111', 'Lab', 6.0), _eval('CS F111', 'Quiz', 5)],
        settings: {
          'overrides': {'y': 2, 'x': 1},
          'batch': 24.0,
        },
      );
      expect(diffSnapshots(a, b).isEmpty, isTrue);
      expect(diffSnapshots(a, a).lines, isEmpty);
    },
  );

  test('courses added, removed, moved and regraded', () {
    final d = diffSnapshots(
      _snap(
        courses: [
          _course('A F1'),
          _course('B F1'),
          _course('C F1'),
          _course('D F1'),
        ],
      ),
      _snap(
        courses: [
          _course('A F1', grade: 10),
          _course('C F1', sem: '1 - 2'),
          _course('D F1', credits: 4),
          _course('E F1'),
        ],
      ),
    );
    expect(d.lines, [
      'Adds 1 course (E F1)',
      'Removes 1 course (B F1)',
      'Moves 1 course (C F1) to another semester',
      'Changes the grade of 1 course (A F1)',
      'Changes the details of 1 course (D F1)',
    ]);
  });

  test('a repeated course is matched by its semester first', () {
    final d = diffSnapshots(
      _snap(
        courses: [_course('A F1', grade: 2), _course('A F1', sem: '2 - 1')],
      ),
      _snap(
        courses: [_course('A F1', sem: '2 - 1'), _course('A F1', grade: 4)],
      ),
    );
    expect(d.lines, ['Changes the grade of 1 course (A F1)']);
  });

  test('marks and settings are counted', () {
    final d = diffSnapshots(
      _snap(
        marks: [
          _eval('A F1', 'Quiz', 5),
          _eval('B F1', 'Quiz', 5),
          _eval('C F1', 'Quiz', 5),
        ],
        settings: {'batch': 24, 'theme': 'White', 'gone': 1},
      ),
      _snap(
        marks: [_eval('A F1', 'Quiz', 9), _eval('B F1', 'Quiz', 5)],
        settings: {'batch': 25, 'theme': 'White', 'fresh': true},
      ),
    );
    expect(d.marks, ['A F1', 'C F1']);
    expect(d.lines, [
      'Changes the marks of 2 courses (A F1, C F1)',
      'Changes 3 settings',
    ]);
  });

  test(
    'an empty copy against a full one, both ways, names three and counts the rest',
    () {
      final full = _snap(
        courses: [for (final c in 'EDCBA'.split('')) _course('$c F1')],
      );
      expect(diffSnapshots(_snap(), full).lines, [
        'Adds 5 courses (A F1, B F1, C F1 and 2 more)',
      ]);
      expect(diffSnapshots(full, _snap()).lines, [
        'Removes 5 courses (A F1, B F1, C F1 and 2 more)',
      ]);
    },
  );

  test('a box the backup lacks is left alone, so it is no change', () {
    final d = diffSnapshots(
      _snap(courses: [_course('A F1')]),
      _snap(courses: null),
    );
    expect(d.isEmpty, isTrue);
  });

  test('text that is no snapshot is refused', () {
    for (final bad in ['', '[]', '{"x":1}', '{"settingsBox":7}']) {
      expect(
        () => diffSnapshots(_snap(), bad),
        throwsFormatException,
        reason: bad,
      );
    }
  });
}

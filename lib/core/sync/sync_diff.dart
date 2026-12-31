import 'dart:convert';

/// What putting one sync snapshot (Sync.snapshot) in place of another changes,
/// in counts and course codes, for the restore dialog. Reads the JSON only: no
/// box is opened or written.
class SyncDiff {
  const SyncDiff({
    this.added = const [],
    this.removed = const [],
    this.moved = const [],
    this.grades = const [],
    this.edited = const [],
    this.marks = const [],
    this.settings = 0,
  });

  /// Course codes, sorted: put in, taken out, moved to another semester, with
  /// another grade, and with only another detail (credits, category).
  final List<String> added, removed, moved, grades, edited;

  /// The courses whose evaluatives or marks setup differ.
  final List<String> marks;

  /// How many saved settings differ.
  final int settings;

  /// Whether the two snapshots hold the same data.
  bool get isEmpty => lines.isEmpty;

  /// One line per kind of change, for people.
  List<String> get lines => [
    if (added.isNotEmpty) 'Adds ${_courses(added)}',
    if (removed.isNotEmpty) 'Removes ${_courses(removed)}',
    if (moved.isNotEmpty) 'Moves ${_courses(moved)} to another semester',
    if (grades.isNotEmpty) 'Changes the grade of ${_courses(grades)}',
    if (edited.isNotEmpty) 'Changes the details of ${_courses(edited)}',
    if (marks.isNotEmpty) 'Changes the marks of ${_courses(marks)}',
    if (settings > 0)
      'Changes $settings ${settings == 1 ? 'setting' : 'settings'}',
  ];

  static String _courses(List<String> ids) {
    const most = 3;
    final n = ids.length;
    final shown = ids.take(most).join(', ');
    final more = n > most ? ' and ${n - most} more' : '';
    return '$n ${n == 1 ? 'course' : 'courses'} ($shown$more)';
  }
}

/// What restoring [to] over [from] changes; both are Sync snapshots. Throws a
/// [FormatException] when either is not one.
SyncDiff diffSnapshots(String from, String to) {
  final a = _boxes(from), b = _boxes(to);
  final added = <String>[], removed = <String>[], moved = <String>[];
  final grades = <String>[], edited = <String>[];
  for (final box in const ['coursesBox', 'offshootBox']) {
    if (b[box] is! List) continue; // a restore leaves a box it lacks alone
    final (pairs, onlyA, onlyB) = _match(_values(a, box), _values(b, box));
    added.addAll(onlyB.map(_id));
    removed.addAll(onlyA.map(_id));
    for (final (x, y) in pairs) {
      if (x['sem'] != y['sem']) moved.add(_id(y));
      if (_gradesOf(x) != _gradesOf(y)) {
        grades.add(_id(y));
      } else if (x['sem'] == y['sem'] && _text(x) != _text(y)) {
        edited.add(_id(y));
      }
    }
  }
  return SyncDiff(
    added: added..sort(),
    removed: removed..sort(),
    moved: moved..sort(),
    grades: grades..sort(),
    edited: edited..sort(),
    marks: [if (b['marksBox'] is List) ..._differing(_marks(a), _marks(b))]
      ..sort(),
    settings:
        b['settingsBox'] is List
            ? _differing(
              _entries(a, 'settingsBox'),
              _entries(b, 'settingsBox'),
            ).length
            : 0,
  );
}

const _names = ['settingsBox', 'coursesBox', 'offshootBox', 'marksBox'];

Map _boxes(String json) {
  final m = jsonDecode(json);
  if (m is! Map || !_names.any((n) => m[n] is List)) {
    throw const FormatException('not a snapshot');
  }
  return m;
}

/// The [key, value] rows of [box], values as compared text; none when absent.
Map<String, String> _entries(Map boxes, String box) => {
  for (final r in boxes[box] is List ? boxes[box] as List : const [])
    if (r case [final k, final v, ...]) '$k': _text(v),
};

List<Map> _values(Map boxes, String box) => [
  for (final r in boxes[box] is List ? boxes[box] as List : const [])
    if (r case [_, final Map v, ...]) v,
];

String _id(Map course) => '${course['id']}';

String _gradesOf(Map c) => _text([c['grade1'], c['grade2'], c['more']]);

/// JSON with its keys in order, so two equal maps give one text.
String _text(Object? v) => jsonEncode(_sorted(v));

Object? _sorted(Object? v) => switch (v) {
  final Map m => {
    for (final k in m.keys.map((k) => '$k').toList()..sort())
      k: _sorted(m[k] ?? m[num.tryParse(k)]),
  },
  final List l => [for (final x in l) _sorted(x)],
  // 3 and 3.0 are one number: the web writes whole doubles without a point.
  final num n when n == n.roundToDouble() && n.isFinite => n.toInt(),
  _ => v,
};

/// Pairs the courses of two lists: the same code, degree and semester first,
/// then the same code and degree (it moved). What is left is only in one.
(List<(Map, Map)>, List<Map>, List<Map>) _match(List<Map> a, List<Map> b) {
  final restA = [...a], restB = [...b];
  final pairs = <(Map, Map)>[];
  for (final fields in const [
    ['id', 'discipline', 'sem'],
    ['id', 'discipline'],
  ]) {
    for (final x in [...restA]) {
      final i = restB.indexWhere((y) => fields.every((f) => x[f] == y[f]));
      if (i < 0) continue;
      pairs.add((x, restB.removeAt(i)));
      restA.remove(x);
    }
  }
  return (pairs, restA, restB);
}

/// Each course's evaluatives and marks setup as one text, whatever their keys
/// and order in the box.
Map<String, String> _marks(Map boxes) {
  final by = <String, List<String>>{};
  for (final v in _values(boxes, 'marksBox')) {
    (by['${v['c']}'] ??= []).add(_text(v));
  }
  return {for (final e in by.entries) e.key: (e.value..sort()).join()};
}

/// The keys whose value differs, or that only one side has.
List<String> _differing(Map<String, String> a, Map<String, String> b) => [
  for (final k in {...a.keys, ...b.keys})
    if (a[k] != b[k]) k,
];

/// The edits an admin makes to the LIVE semester, in memory only (nothing is stored until
/// Publish). It holds the raw meta and chunk docs as read from Firestore, so unknown keys survive,
/// and a working copy of the chunks. A section is `{ty, no, prof[], profIds[]?, slots, room?}`.
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/timetable/manual_row.dart';
import 'package:flutter/foundation.dart';

String _canon(Object? v) => jsonEncode(_sorted(v));
Object? _sorted(Object? v) =>
    v is Map
        ? {for (final k in (v.keys.toList()..sort())) '$k': _sorted(v[k])}
        : v is List
        ? [for (final e in v) _sorted(e)]
        : v;

Object? _copy(Object? v) => jsonDecode(jsonEncode(v));

List<String> _names(String s) => [
  for (final n in s.split(','))
    if (n.trim().isNotEmpty) n.trim(),
];

/// `'CS F111|L1'`.
String sectionKey(String course, String ty, int no) => '$course|$ty$no';

class TimetableDraft extends ChangeNotifier {
  /// [meta] and [chunks] are the docs as `TimetableAdminStore.read` returns them.
  TimetableDraft(this.meta, List<Map<String, dynamic>> chunks)
    : _orig = [
        for (final c in chunks) Map<String, dynamic>.from(_copy(c) as Map),
      ],
      _work = [
        for (final c in chunks) Map<String, dynamic>.from(_copy(c) as Map),
      ] {
    _origSecs = _secs(_orig);
  }

  final Map<String, dynamic> meta;
  final List<Map<String, dynamic>> _orig;
  List<Map<String, dynamic>> _work;
  late final Map<String, String> _origSecs;

  /// The working chunks (edits applied).
  List<Map<String, dynamic>> get chunks => _work;

  /// Every course by id, as `{t, sec, ...}`.
  Map<String, Map<String, dynamic>> get courses => {
    for (final c in _work)
      for (final e in ((c['courses'] as Map?) ?? const {}).entries)
        '${e.key}': e.value as Map<String, dynamic>,
  };

  static Map<String, String> _secs(List<Map<String, dynamic>> chunks) => {
    for (final c in chunks)
      for (final e in ((c['courses'] as Map?) ?? const {}).entries)
        for (final s in ((e.value as Map)['sec'] as List? ?? const []))
          sectionKey(
            '${e.key}',
            (s as Map)['ty'] as String,
            (s['no'] as num).toInt(),
          ): _canon(s),
  };

  Map<String, dynamic>? _course(String id) {
    for (final c in _work) {
      final m = c['courses'] as Map?;
      if (m != null && m[id] != null) return m[id] as Map<String, dynamic>;
    }
    return null;
  }

  /// The row a section edit starts from. Slots with different times per day are shown with the
  /// first slot's time (the sheet says so).
  ManualRow rowOf(String course, Map section) {
    final slots = (section['slots'] as List? ?? const []).cast<Map>();
    return ManualRow(
      course: course,
      title: (_course(course)?['t'] as String?) ?? '',
      type: section['ty'] as String,
      no: (section['no'] as num).toInt(),
      days: [for (final s in slots) (s['d'] as num).toInt()],
      start: slots.isEmpty ? 540 : (slots.first['s'] as num).toInt(),
      end: slots.isEmpty ? 590 : (slots.first['e'] as num).toInt(),
      room: (section['room'] as String?) ?? '',
      prof: ((section['prof'] as List?) ?? const []).join(', '),
    );
  }

  /// Whether the section runs at different times on different days.
  static bool mixedTimes(Map section) =>
      {
        for (final s in (section['slots'] as List? ?? const []).cast<Map>())
          '${s['s']}-${s['e']}',
      }.length >
      1;

  /// Sets [row] as a section of its course: replaces [old] (`(ty, no)`) when editing, adds one
  /// when [old] is null. Keys the form does not know survive; `profIds` goes if `prof` changed.
  /// Throws [StateError] if the course is unknown or the new ty+no is another section's.
  void save(ManualRow row, {(String, int)? old}) {
    final c = _course(row.course);
    if (c == null) throw StateError('${row.course} is not in this timetable');
    final sec = (c['sec'] as List).cast<Map<String, dynamic>>();
    final i =
        old == null
            ? -1
            : sec.indexWhere((s) => s['ty'] == old.$1 && s['no'] == old.$2);
    final clash = sec.indexWhere(
      (s) => s['ty'] == row.type && s['no'] == row.no,
    );
    if (clash != -1 && clash != i) {
      throw StateError('Section ${row.type}${row.no} already exists');
    }
    final next = row.section;
    if (i == -1) {
      sec.add({...next, 'prof': _names(row.prof)});
    } else {
      final was = sec[i];
      final same = ((was['prof'] as List?) ?? const []).join(', ') == row.prof;
      sec[i] = {
        ...was,
        ...next,
        if (same) 'prof': was['prof'] else 'prof': _names(row.prof),
      };
      if (!same) sec[i].remove('profIds');
      if (row.room.isEmpty) sec[i].remove('room');
    }
    notifyListeners();
  }

  /// Removes a section; the last section of a course stays (whole courses are the owner's).
  void remove(String course, String ty, int no) {
    final sec = (_course(course)?['sec'] as List?)?.cast<Map>();
    if (sec == null || sec.length < 2) return;
    sec.removeWhere((s) => s['ty'] == ty && s['no'] == no);
    notifyListeners();
  }

  /// The published sections of [course] that the draft has removed.
  List<Map<String, dynamic>> removedIn(String course) {
    final now = _secs(_work);
    return [
      for (final c in _orig)
        for (final s
            in (((c['courses'] as Map?)?[course] as Map?)?['sec'] as List? ??
                const []))
          if (!now.containsKey(
            sectionKey(
              course,
              (s as Map)['ty'] as String,
              (s['no'] as num).toInt(),
            ),
          ))
            Map<String, dynamic>.from(_copy(s) as Map),
    ];
  }

  /// Puts a removed published section back.
  void restore(String course, String ty, int no) {
    final sec = (_course(course)?['sec'] as List?)?.cast<Map>();
    if (sec == null) return;
    for (final s in removedIn(course)) {
      if (s['ty'] == ty && s['no'] == no) sec.add(s);
    }
    notifyListeners();
  }

  bool canRemove(String course) =>
      ((_course(course)?['sec'] as List?)?.length ?? 0) > 1;

  /// Whether this section differs from the published one, or is new.
  bool changed(String course, String ty, int no) {
    final c = _course(course);
    final s = (c?['sec'] as List?)?.cast<Map>().where(
      (s) => s['ty'] == ty && s['no'] == no,
    );
    return s != null &&
        s.isNotEmpty &&
        _origSecs[sectionKey(course, ty, no)] != _canon(s.first);
  }

  /// Counts of sections changed, added and removed against the published semester.
  ({int changed, int added, int removed}) get diff {
    final now = _secs(_work);
    var ch = 0, add = 0;
    for (final e in now.entries) {
      final o = _origSecs[e.key];
      if (o == null) {
        add++;
      } else if (o != e.value) {
        ch++;
      }
    }
    return (
      changed: ch,
      added: add,
      removed: _origSecs.keys.where((k) => !now.containsKey(k)).length,
    );
  }

  int get count {
    final d = diff;
    return d.changed + d.added + d.removed;
  }

  /// Chunks whose courses differ from the published ones.
  List<int> get changedChunkIndexes => [
    for (var n = 0; n < _work.length; n++)
      if (n >= _orig.length ||
          _canon(_work[n]['courses']) != _canon(_orig[n]['courses']))
        n,
  ];

  /// The published chunks, to hand to the publisher so unchanged ones are not rewritten.
  List<Map<String, dynamic>> get published => _orig;

  /// All courses, to re-pack into chunks when a changed chunk outgrows the limit.
  Map<String, dynamic> get allCourses => {
    for (final e in courses.entries) e.key: e.value,
  };

  /// Replaces the chunks (after a re-pack).
  void adoptChunks(List<Map<String, dynamic>> chunks) {
    _work = chunks;
    notifyListeners();
  }

  void discard() {
    _work = [for (final c in _orig) Map<String, dynamic>.from(_copy(c) as Map)];
    notifyListeners();
  }
}

/// A section the admin typed in for a PDF row the reader could not parse (screen only until
/// published), and its merge into the extracted courses in the published shape
/// (`{t, sec: [{ty, no, prof, slots: [{d, s, e}], room?}]}`, docs/topics/02_data_sync_and_hive.md).
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';

const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

/// `9:00` or `09:00` to minutes since midnight; null if not a time.
int? parseClock(String s) {
  final m = RegExp(r'^\s*(\d{1,2})[:.](\d{2})\s*$').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m[1]!), min = int.parse(m[2]!);
  return h > 23 || min > 59 ? null : h * 60 + min;
}

class ManualRow {
  const ManualRow({
    required this.course,
    required this.title,
    required this.type,
    required this.no,
    required this.days,
    required this.start,
    required this.end,
    this.room = '',
    this.prof = '',
  });

  /// `CS F111`.
  final String course, title;

  /// `L`, `T` or `P`.
  final String type;
  final int no;

  /// 1 (Mon) to 6 (Sat).
  final List<int> days;
  final int start, end;
  final String room, prof;

  Map<String, dynamic> get section => {
    'ty': type,
    'no': no,
    'prof': [
      for (final n in prof.split(','))
        if (n.trim().isNotEmpty) n.trim(),
    ],
    'slots': [
      for (final d in days) {'d': d, 's': start, 'e': end},
    ],
    if (room.isNotEmpty) 'room': room,
  };
}

/// [courses] with each of [rows] added: a new course is created from the row's title; a section
/// with the same type and number replaces the old one. [courses] is not changed.
Map<String, dynamic> mergeRows(
  Map<String, dynamic> courses,
  Iterable<ManualRow> rows,
) {
  final out = Map<String, dynamic>.from(jsonDecode(jsonEncode(courses)) as Map);
  for (final r in rows) {
    final c = Map<String, dynamic>.from(
      (out[r.course] as Map?) ?? {'t': r.title, 'sec': <Object?>[]},
    );
    final sec = [
      for (final s in c['sec'] as List)
        if (!((s as Map)['ty'] == r.type && s['no'] == r.no)) s,
      r.section,
    ];
    out[r.course] = {...c, 'sec': sec};
  }
  return out;
}

/// Whether every chunk's courses fit the Firestore chunk limit.
bool chunksFit(List<Map<String, dynamic>> chunks) => chunks.every(
  (c) => utf8.encode(jsonEncode(c['courses'])).length <= ttChunkBytes,
);

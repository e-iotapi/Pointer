import 'dart:convert';

import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/course_link.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:hive_ce/hive.dart';

/// The JSON shape of the `users/{uid}` snapshot (Sync, lib/sync.dart): pure
/// encode, validate and decode, no Firestore and no box writes.

/// One box value as JSON. Catalogue courses are stored by id; title and
/// credits come from the catalogue (core/storage/course_link.dart,
/// docs/topics/02_data_sync_and_hive.md).
dynamic encodeSyncValue(dynamic v) =>
    v is Course
        ? encodeCourse(v)
        : v is Evaluative
        ? v.toJson()
        : v is CourseConfig
        ? v.toJson()
        : v;

/// [boxes] as one JSON string: `{"format": 2, box: [[key, value], ...]}`.
String encodeSyncSnapshot(List<String> boxes, Box Function(String) boxOf) =>
    jsonEncode({
      // 2: catalogue courses stored by id (course_link.dart).
      'format': 2,
      for (final n in boxes)
        n: [
          for (final k in boxOf(n).keys) [k, encodeSyncValue(boxOf(n).get(k))],
        ],
    });

/// Parses a snapshot and checks it actually looks like one, so a stray file
/// can't silently wipe every box. Returns {boxName: rowCount}.
Map<String, int> validateSyncSnapshot(String json, List<String> boxes) {
  final decoded = jsonDecode(json);
  if (decoded is! Map) {
    throw const FormatException('File is not a JSON object');
  }
  final counts = <String, int>{
    for (final n in boxes)
      if (decoded[n] is List) n: (decoded[n] as List).length,
  };
  if (counts.isEmpty) {
    throw const FormatException(
      'No settingsBox, coursesBox or offshootBox found in this file',
    );
  }
  return counts;
}

/// Validates [json] and decodes every box it holds, before any box is
/// cleared: a bad row throws here while local data is intact (BRK-004).
/// Boxes absent from [json] are absent from the result.
Map<String, Map<dynamic, dynamic>> decodeSyncSnapshot(
  String json,
  List<String> boxes,
) {
  validateSyncSnapshot(json, boxes);
  final data = Map<String, dynamic>.from(jsonDecode(json));
  return {
    for (final n in boxes)
      if (data[n] is List)
        n: {
          for (final r in data[n] as List)
            r[0]:
                n == 'settingsBox'
                    ? r[1]
                    : n == 'marksBox'
                    ? marksFromJson(Map.from(r[1]))
                    : decodeCourse(Map.from(r[1])),
        },
  };
}

/// Publishes a checked timetable in ONE audited batch, as the owner script does: the meta doc,
/// the changed chunk docs, the `current` pointer, the audit entry and +1 on the campus head's
/// `v.timetable` (firestore.rules `ttOk` and `pathBumped` demand exactly that).
///
/// An edit of the live semester (`editedSections`) is the same batch with only the changed
/// chunks: 1 read, then 1 meta + changed chunks + pointer + audit + head writes (4 to 6).
///
/// Cost per publish: 1 read (the campus head) and 1 meta + changed chunks (all, for a new
/// semester) + 1 pointer + 1 audit + 1 head writes. Older semesters are never touched.
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Rules: `chunks` is an int 1 to 40.
const ttMaxChunks = 40;

String _canon(Object? v) => jsonEncode(_sorted(v));
Object? _sorted(Object? v) =>
    v is Map
        ? {for (final k in (v.keys.toList()..sort())) k: _sorted(v[k])}
        : v is List
        ? [for (final e in v) _sorted(e)]
        : v;

class TimetablePublisher {
  TimetablePublisher(this.roles);
  final RoleStore roles;
  FirebaseFirestore get _db => roles.db;

  /// Writes [doc] (from `TtExtract.doc`) and [chunks] for [campus]/[sem]. [live] is the chunk
  /// list of the same semester when replacing it: chunks equal to it are not rewritten.
  /// [editedSections] marks an edit of the live semester (audit `edit timetable`, with the
  /// section count). Returns the new marker.
  Future<int> publish({
    required String campus,
    required String sem,
    required Map<String, dynamic> doc,
    required List<Map<String, dynamic>> chunks,
    List<Map<String, dynamic>>? live,
    int? editedSections,
  }) async {
    if (chunks.isEmpty || chunks.length > ttMaxChunks) {
      throw ArgumentError('A timetable takes 1 to $ttMaxChunks chunks');
    }
    final head = (await headRef(_db, campus).get()).data();
    final marker =
        (((head?['v'] as Map?)?['timetable'] as num?)?.toInt() ?? 0) + 1;
    final b = _db.batch();
    final courses = chunks.fold<int>(
      0,
      (n, c) => n + (c['courses'] as Map).length,
    );
    final written = [
      for (var n = 0; n < chunks.length; n++)
        if (live == null ||
            n >= live.length ||
            _canon(live[n]['courses']) != _canon(chunks[n]['courses']))
          n,
    ];
    final id = roles.logInto(
      b,
      path: 'timetable/$campus|$sem',
      summary: editedSections == null ? 'publish timetable' : 'edit timetable',
      campus: campus,
      after:
          editedSections == null
              ? {'sem': sem, 'courses': courses, 'chunks': chunks.length}
              : {
                'sem': sem,
                'sections': editedSections,
                'chunks': written.length,
              },
    );
    final col = _db.collection('timetable');
    for (var n = 0; n < chunks.length; n++) {
      if (written.contains(n)) {
        b.set(col.doc('$campus|$sem|$n'), {
          'n': n,
          'courses': chunks[n]['courses'],
        });
      }
    }
    b.set(col.doc('$campus|$sem'), {
      'v': 1,
      'sem': sem,
      'campus': campus,
      'hours': doc['hours'],
      'examSlots': doc['examSlots'],
      'events': doc['events'],
      'chunks': chunks.length,
      'publishedAt': FieldValue.serverTimestamp(),
      'marker': marker,
      'auditId': id,
    });
    b.set(col.doc('$campus|current'), {'sem': sem, 'marker': marker});
    bumpPath(b, _db, campus, Paths.timetable);
    await b.commit();
    return marker;
  }
}

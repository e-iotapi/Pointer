/// Reads published timetables straight from Firestore, by semester: what the admin Timetable
/// page lists and shows, and what a student reads when they open a past semester
/// (docs/topics/02_data_sync_and_hive.md). The Worker serves only the current one.
///
/// Reads: `semesters` is 1 per semester doc; `read` is 1 + chunks. The student paths
/// (`pastSemesters`, `semester`) save into the shared cache, so a second open costs none.
library;

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive_ce/hive.dart';

/// `timetable/<campus>|current`.
class TtLive {
  const TtLive(this.sem, this.marker);
  final String sem;
  final int marker;
}

/// One published semester's meta doc.
class TtSemInfo {
  const TtSemInfo({
    required this.sem,
    required this.chunks,
    required this.publishedAt,
    required this.marker,
  });
  final String sem;
  final int chunks, publishedAt, marker;

  static TtSemInfo fromJson(Map m) => TtSemInfo(
    sem: m['sem'] as String,
    chunks: (m['chunks'] as num).toInt(),
    publishedAt: ((m['publishedAt'] as num?) ?? 0).toInt(),
    marker: ((m['marker'] as num?) ?? 0).toInt(),
  );
  Map<String, dynamic> toJson() => {
    'sem': sem,
    'chunks': chunks,
    'publishedAt': publishedAt,
    'marker': marker,
  };
}

/// `'2026-1'` -> `'2026-27 Sem 1'`; anything else is returned as is.
String semLabel(String sem) {
  final m = RegExp(r'^(\d{4})-([12])$').firstMatch(sem);
  if (m == null) return sem;
  final y = int.parse(m[1]!);
  return '$y-${((y + 1) % 100).toString().padLeft(2, '0')} Sem ${m[2]}';
}

const _listMaxAge = Duration(days: 1);
const _semMaxAge = Duration(days: 30);

class TimetableAdminStore {
  /// [cache] is the shared cache box for the student paths; it defaults to the open one.
  TimetableAdminStore(this.db, {this.cache});
  final FirebaseFirestore db;
  final Box? cache;

  CollectionReference<Map<String, dynamic>> get _col =>
      db.collection('timetable');

  static int _ms(Object? at) =>
      at is Timestamp ? at.millisecondsSinceEpoch : ((at as num?) ?? 0).toInt();

  /// The live semester (1 read), or null when nothing is published.
  Future<TtLive?> live(String campus) async {
    final d = (await _col.doc('$campus|current').get()).data();
    final sem = d?['sem'] as String?;
    return sem == null
        ? null
        : TtLive(sem, ((d?['marker'] as num?) ?? 0).toInt());
  }

  /// Every published semester of [campus], newest first (1 read each; chunk docs have no
  /// `campus` field, so they are not read).
  Future<List<TtSemInfo>> semesters(String campus) async {
    final q = await _col.where('campus', isEqualTo: campus).get();
    return [
      for (final d in q.docs)
        if (d.data()['sem'] is String && d.data()['chunks'] is num)
          TtSemInfo.fromJson({
            ...d.data(),
            'publishedAt': _ms(d.data()['publishedAt']),
          }),
    ]..sort((a, b) => b.sem.compareTo(a.sem));
  }

  /// A semester's raw docs (1 + chunks reads), so unknown fields survive an edit.
  Future<({Map<String, dynamic> meta, List<Map<String, dynamic>> chunks})?>
  read(String campus, String sem) async {
    final meta = (await _col.doc('$campus|$sem').get()).data();
    if (meta == null) return null;
    final n = (meta['chunks'] as num).toInt();
    final docs = await Future.wait([
      for (var i = 0; i < n; i++) _col.doc('$campus|$sem|$i').get(),
    ]);
    return (
      meta: meta,
      chunks: [for (final c in docs) c.data() ?? <String, dynamic>{}],
    );
  }

  /// The raw docs merged into the app's [Timetable].
  Future<Timetable?> parsed(String campus, String sem) async {
    final r = await read(campus, sem);
    if (r == null) return null;
    return Timetable.fromJson({
      ...r.meta,
      'campus': campus,
      'publishedAt': _ms(r.meta['publishedAt']),
      'courses': {
        for (final c in r.chunks)
          ...((c['courses'] as Map?)?.cast<String, Object?>() ?? const {}),
      },
    });
  }

  /// A student opening "Past semesters": the list, saved for a day.
  Future<List<TtSemInfo>> pastSemesters(String campus) =>
      cacheFirst<List<TtSemInfo>>(
        key: 'ttsems|$campus',
        box: cache,
        maxAge: _listMaxAge,
        fetch: () => semesters(campus),
        encode: (l) => [for (final s in l) s.toJson()],
        decode:
            (o) => [for (final m in o as List) TtSemInfo.fromJson(m as Map)],
      );

  /// A student opening one past semester: saved for a month. [fresh] (the admin viewer)
  /// waits for a new read instead.
  Future<Timetable?> semester(
    String campus,
    String sem, {
    bool fresh = false,
  }) => cacheFirst<Timetable?>(
    key: 'ttsem|$campus|$sem',
    box: cache,
    maxAge: fresh ? Duration.zero : _semMaxAge,
    awaitStale: fresh,
    fetch: () => parsed(campus, sem),
    encode: (t) => t?.toJson(),
    decode: (o) => o == null ? null : Timetable.fromJson(o as Map),
  );
}

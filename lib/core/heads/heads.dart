/// `heads/{campus}`: one small document per campus that says what moved —
/// the catalogue version, the public contact, and a version per offering —
/// so an app open reads it (at most every [headMaxAge]) instead of polling
/// each of those (docs/topics/04_quota_and_perf.md).
///
/// Budget: ≤ 1 read per open older than [headMaxAge] per user; writers add
/// one merge-set to a batch they already commit (no extra read).
library;

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads_client.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/load/quota_guard.dart'
    show calmMode, quotaGuard;
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// A campus's `heads/{campus}` document: small version counters that let
/// the app skip reads when nothing changed.
class Head {
  const Head({
    this.catalog,
    this.catalogSchema,
    this.contact,
    this.offerings = const {},
    this.v = const {},
    this.calm = false,
  });

  /// The owner's calm switch (A6): only the open screen loads; no
  /// background prefetch or live re-reads. Absent means false.
  final bool calm;

  /// The published catalogue's version and schema, when published since
  /// heads existed.
  final int? catalog, catalogSchema;

  /// The public contact as `config/public` holds it.
  final Map<String, Object?>? contact;

  /// `'<courseId>|<term>'` → a counter each scheme save moves.
  final Map<String, int> offerings;

  /// Marker path (see `Paths`) → a counter each write to that shared data
  /// moves.
  final Map<String, int> v;

  /// The marker of [path], or `null`.
  int? version(String path) => v[path];

  /// The counter of [courseId]'s scheme in [term], or `null`.
  int? offering(String courseId, String term) =>
      offerings[offeringKey(courseId, term)];

  /// Reads a head from its document data.
  static Head fromMap(Map m) => Head(
    catalog: (m['catalog'] as num?)?.toInt(),
    catalogSchema: (m['catalogSchema'] as num?)?.toInt(),
    contact: (m['contact'] as Map?)?.cast<String, Object?>(),
    offerings: {
      for (final e in ((m['offerings'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    },
    v: {
      for (final e in ((m['v'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    },
    calm: m['calm'] == true,
  );

  /// Serialises the head for the cache.
  Map<String, Object?> toMap() => {
    'catalog': catalog,
    'catalogSchema': catalogSchema,
    'contact': contact,
    'offerings': offerings,
    'v': v,
    'calm': calm,
  };
}

/// The [Head.offerings] key for [courseId] in [term].
String offeringKey(String courseId, String term) => '$courseId|$term';

/// The head document of [campus].
DocumentReference<Map<String, dynamic>> headRef(
  FirebaseFirestore db,
  String campus,
) => db.collection('heads').doc(campus);

/// While now is before this, [headFor] skips the Worker and reads Firestore:
/// set by writers that just changed the head, whose own next read must not
/// meet the Worker's older copy.
DateTime? skipWorkerUntil;

/// [campus]'s head: cached, refreshed in the background past [headMaxAge].
/// Null when none is written yet or it cannot be read.
///
/// [awaitStale]: wait for the refresh when the cache is old (the catalogue
/// check does, so a publish lands on the first open past [headMaxAge] rather
/// than the one after; same single read).
///
/// While the live socket is on this campus ([LiveHeads.liveOn]) its hello and
/// frames keep the saved markers current, so the refresh waits for
/// [fullReadEvery]. Frames carry no `catalog` or `calm`: an [awaitStale]
/// caller (the catalogue check at each open) keeps [headMaxAge].
///
/// The fetch asks the Worker first when [headsUrl] is set ([worker] swaps it
/// out for tests), then Firestore if it has nothing or fails.
Future<Head?> headFor(
  String campus, {
  FirebaseFirestore? db,
  bool awaitStale = false,
  Future<Map<String, dynamic>?> Function(String campus) worker = workerHead,
}) async {
  try {
    final head = await cacheFirst<Head?>(
      key: 'head|$campus',
      maxAge:
          !awaitStale && LiveHeads.liveOn(campus) ? fullReadEvery : headMaxAge,
      awaitStale: awaitStale,
      fetch: () async {
        Head? fetched;
        final skip = skipWorkerUntil;
        if (skip == null || !DateTime.now().isBefore(skip)) {
          try {
            final w = await worker(campus);
            if (w != null && w.isNotEmpty) fetched = Head.fromMap(w);
          } on Object {
            // fall through to Firestore
          }
        }
        if (fetched == null) {
          try {
            final m =
                (await headRef(db ?? FirebaseFirestore.instance, campus).get())
                    .data();
            if (m != null) fetched = Head.fromMap(m);
          } on Object catch (e) {
            quotaGuard.note(e); // also on the background refresh
            rethrow;
          }
        }
        calmMode.value = fetched?.calm ?? false; // background refresh too
        return fetched;
      },
      encode: (h) => h?.toMap(),
      decode: (v) => v == null ? null : Head.fromMap(v as Map),
    );
    calmMode.value = head?.calm ?? false;
    return head;
  } on Object {
    return null;
  }
}

/// In a scheme-saving batch: moves each course's offering version on its
/// campus's head, so students re-read only what changed.
void bumpOfferings(
  WriteBatch b,
  FirebaseFirestore db,
  String campus,
  String term,
  Iterable<String> courseIds,
) => b.set(headRef(db, campus), {
  'offerings': {
    for (final c in courseIds) offeringKey(c, term): FieldValue.increment(1),
  },
}, SetOptions(merge: true));

/// In a write batch: moves [path]'s marker on [campus]'s head by one.
void bumpPath(WriteBatch b, FirebaseFirestore db, String campus, String path) {
  LiveHeads.noteBump(
    campus,
    path,
  ); // the poke after the commit names this campus
  b.set(headRef(db, campus), {
    'v': {path: FieldValue.increment(1)},
  }, SetOptions(merge: true));
}

/// The same on every campus head (owners, terms).
void bumpPathOnAllHeads(WriteBatch b, FirebaseFirestore db, String path) {
  for (final c in Campus.values) {
    bumpPath(b, db, c.name, path);
  }
}

/// Every campus head, for writes that concern all of them (a catalogue
/// publish, the public contact).
void setOnAllHeads(
  WriteBatch b,
  FirebaseFirestore db,
  Map<String, Object?> fields,
) {
  for (final c in Campus.values) {
    b.set(headRef(db, c.name), fields, SetOptions(merge: true));
  }
}

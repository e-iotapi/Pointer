/// The compulsory-reviews gate as the student's screens read it.
library;

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/reviews/gate.dart';
import 'package:cgpa_calculator/core/reviews/gate_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart' show markerOf;
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/core/reviews/mine_filter.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// The signed-in person's gate store, or `null` before sign-in.
GateStore? get gateStore => switch (roleStore) {
  final r? => GateStore(r),
  null => null,
};

/// The electives (HEL/DEL/OPEL, never CDCs: [electiveIds], the category the
/// requirement cards use) the student has a result for. One still in progress
/// or left blank is not taken yet.
List<Course> electivesTaken() {
  final ids = electiveIds(allCourses(), AppSettings.instance.discipline);
  return [
    for (final c in allCourses())
      if (ids.contains(c.id) &&
          c.grade1 != GradeCode.ongoing &&
          c.grade1 != GradeCode.clr &&
          c.grade1 != GradeCode.dash &&
          c.grade1 != GradeCode.w)
        c,
  ];
}

/// The student's own reviews, from the saved "mine" copies. Their own are
/// never imported and always carry stars and a would-take answer; one whose
/// copy is not saved yet was posted from here, so it counts.
int myReviewCount() {
  final store = reviewStore;
  if (store == null) return 0;
  final remembered = myReviewedCourses().toSet();
  var n = 0;
  for (final id in remembered) {
    final r = store.peekMine(id);
    if (r == null || r.stars > 0) n++;
  }
  // Reviews this device does not remember (posted on another device, or the
  // list replaced by a sync): their saved copies, read by [refreshGate].
  for (final c in electivesTaken()) {
    if (remembered.contains(c.id)) continue;
    final r = store.peekMine(c.id);
    if (r != null && r.stars > 0) n++;
  }
  return n;
}

/// Where the student stands now, read from saved copies only: a gate never
/// loaded is off, so nothing is locked and nothing spins.
GateState myGate(String campus) => gateState(
  on: gateStore?.peekOf(campus) ?? false,
  currentsem: AppSettings.instance.sem,
  electivesTaken: electivesTaken().length,
  myReviewCount: myReviewCount(),
);

/// Loads the gate into its saved copy; a failure keeps the one saved.
Future<void> refreshGate(String campus) async {
  try {
    await gateStore?.of(campus);
  } catch (_) {
    // The saved gate stands.
  }
}

/// Still locked: the reviews themselves decide, not this device's list of
/// them (another device posted them, or a sync replaced the list). Reads each
/// elective taken and not remembered (one cached read each, only while
/// locked) and remembers the ones reviewed. A prefetch job, never the UI's.
Future<void> recoverMyReviews(String campus) async {
  final store = reviewStore;
  if (store == null || myGate(campus) != GateState.locked) return;
  final known = myReviewedCourses().toSet();
  for (final c in electivesTaken()) {
    if (known.contains(c.id)) continue;
    try {
      if (await store.mine(c.id) != null) await rememberReview(c.id);
    } catch (_) {
      // Offline: the saved state stands.
    }
  }
}

/// The short code the boards print for an elective's stored tag.
String electiveCode(String tag) => switch (Elective.fromTag(tag)) {
  Elective.humanity => 'HEL',
  Elective.open => 'OPEL',
  Elective.del1 || Elective.del2 => 'DEL',
  _ => tag,
};

/// The switch as the staff rows show it: on or off, who turned it on, when
/// (ms since epoch).
typedef GateInfo = ({bool on, String? by, int? at});

GateInfo _decodeInfo(Object? o) {
  final m = o as Map;
  return (
    on: m['on'] == true,
    by: m['by'] as String?,
    at: (m['at'] as num?)?.toInt(),
  );
}

/// The saved [gateInfo] for [campus], or null.
GateInfo? peekGateInfo(String campus) =>
    peekCache<GateInfo>('gateinfo|$campus', _decodeInfo);

/// `reviewGate/<campus>` with its audit fields, cached under the gate's
/// marker. A GateStore.set forgets `gate|`, and the marker it moves retires
/// this copy.
Future<GateInfo> gateInfo(String campus) async {
  final db = roleStore!.db;
  return cacheFirst<GateInfo>(
    key: 'gateinfo|$campus',
    maxAge: gateMaxAge,
    version: await markerOf(db, campus, Paths.reviewGate),
    fetch: () async {
      final m = (await db.collection('reviewGate').doc(campus).get()).data();
      return (
        on: m?['on'] == true,
        by: (m?['by'] as Map?)?['name'] as String?,
        at: (m?['at'] as Timestamp?)?.millisecondsSinceEpoch,
      );
    },
    encode: (v) => {'on': v.on, 'by': v.by, 'at': v.at},
    decode: _decodeInfo,
  );
}

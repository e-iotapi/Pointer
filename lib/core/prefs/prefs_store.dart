// User prefs (docs/topics/02_data_sync_and_hive.md): three bool flags on users/{uid}.prefs,
// mirrored in deviceBox so reads are synchronous and work offline.
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

const _kOffshoot = 'offshootHidden';
const _kTour = 'tourSeen';
const _kBeta = 'betaOptIn';

/// The Offshoot tab's hidden flag, for Home to listen to. Set by
/// [PrefsStore] only; read straight from deviceBox when the store is built.
final offshootHiddenNow = ValueNotifier<bool>(false);

/// Courses starred on Course resources, on this device only.
// ponytail: device-local; sync via `prefs` (rules allow-list) if asked.
Set<String> starredCourses() => {
  ...?(Hive.isBoxOpen(deviceBoxName)
          ? Hive.box(deviceBoxName).get('pref.starred') as List?
          : null)
      ?.cast<String>(),
};

/// Stars or unstars [id]. The box updates in memory at once; the disk write
/// is not awaited (UI path).
void toggleStar(String id) {
  if (!Hive.isBoxOpen(deviceBoxName)) return;
  final s = starredCourses();
  if (!s.remove(id)) s.add(id);
  Hive.box(deviceBoxName).put('pref.starred', s.toList()..sort());
}

/// Features whose NEW tag this device has opened (`CountBadge.newUntil`).
// shortcut: device-local, so another device shows the tag again until its date; sync via `prefs` if asked.
Set<String> newSeen() => {
  ...?(Hive.isBoxOpen(deviceBoxName)
          ? Hive.box(deviceBoxName).get('pref.newSeen') as List?
          : null)
      ?.cast<String>(),
};

/// Marks [id] opened, so its NEW tag goes. Not awaited (UI path).
void markNewSeen(String id) {
  if (!Hive.isBoxOpen(deviceBoxName)) return;
  final s = newSeen();
  if (s.add(id)) {
    Hive.box(deviceBoxName).put('pref.newSeen', s.toList()..sort());
  }
}

/// The signed-in user's store; set in `startApp`, null before.
PrefsStore? prefsStore;

class PrefsStore {
  PrefsStore(this.db, {required this.uid}) {
    offshootHiddenNow.value = offshootHidden;
  }

  final FirebaseFirestore db;
  final String uid;

  /// True once the server answered [pull] (with prefs or without), so a flag
  /// that is still unset really is unset. The first-sign-in tour waits on it.
  final pulled = ValueNotifier<bool>(false);

  Box? get _box =>
      Hive.isBoxOpen(deviceBoxName) ? Hive.box(deviceBoxName) : null;

  bool _get(String k) => _box?.get('pref.$k') == true;

  bool get offshootHidden => _get(_kOffshoot);
  bool get tourSeen => _get(_kTour);

  Future<void> setOffshootHidden(bool v) => _set(_kOffshoot, v);
  Future<void> setTourSeen(bool v) => _set(_kTour, v);

  /// QA-25: the person chose the beta. Also saved in localStorage, which
  /// `web/index.html` reads before Flutter starts.
  bool get betaOptIn => _get(_kBeta);

  Future<void> setBetaOptIn(bool v) {
    setBetaMirror(v);
    return _set(_kBeta, v);
  }

  /// Makes the loader's flag match [betaOptIn] (a new device, or a choice
  /// made on another one) and reloads once into the right build. Not on a
  /// `?channel=` load, which is a one-off. Once the flag matches, nothing
  /// more happens, so a beta that cannot load never loops.
  @visibleForTesting
  void followAccount() {
    final want = betaOptIn;
    if (betaMirror() == want) return;
    setBetaMirror(want);
    final now = appChannel();
    if (now == null || channelOverridden()) return;
    if ((now == AppChannel.beta) != want) reloadPage();
  }

  /// Local value first (it stands whatever the server says), then the merge.
  Future<void> _set(String k, bool v) async {
    await _box?.put('pref.$k', v);
    if (k == _kOffshoot) offshootHiddenNow.value = v;
    try {
      await merge(k, v);
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'not-found') return;
      // No user doc yet (first sync push not made): the rules refuse the
      // create. The local value stands and the next pull/set retries.
      if (e.code == 'permission-denied' && !await docExists()) return;
      rethrow;
    }
  }

  @visibleForTesting
  Future<void> merge(String k, bool v) => db.collection('users').doc(uid).set({
    'prefs': {k: v},
  }, SetOptions(merge: true));

  @visibleForTesting
  Future<bool> docExists() async {
    try {
      return (await db.collection('users').doc(uid).get()).exists;
    } on FirebaseException {
      return true; // cannot tell: let the original error surface
    }
  }

  /// Takes the server's flags into deviceBox. Offline or no doc: no change.
  /// At most one read a day per device and account: the time of
  /// the last good pull sits in deviceBox, which sign-out clears.
  Future<void> pull() async {
    final box = _box;
    final at = box?.get('prefs_pulled_at') as int?;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (at != null &&
        box?.get('prefs_pulled_uid') == uid &&
        now - at < const Duration(hours: 24).inMilliseconds) {
      pulled.value = true;
      return;
    }
    try {
      final s = await db.collection('users').doc(uid).get();
      await box?.putAll({'prefs_pulled_at': now, 'prefs_pulled_uid': uid});
      final p = s.data()?['prefs'];
      if (p is! Map) {
        pulled.value = true;
        followAccount();
        return;
      }
      for (final k in [_kOffshoot, _kTour, _kBeta]) {
        if (p[k] is bool) await _box?.put('pref.$k', p[k]);
      }
      offshootHiddenNow.value = offshootHidden;
      pulled.value = true;
      followAccount();
    } on FirebaseException {
      // unavailable, or not signed in yet: keep what the device has.
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:cgpa_calculator/app/tier_map.g.dart' show tierOf;
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/load/quota_guard.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/perf/perf.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:cgpa_calculator/core/storage/course_link.dart';
import 'package:cgpa_calculator/core/storage/migrations.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

/// Keeps the three Hive boxes mirrored into a single Firestore document.
///
/// The whole local state is pushed as one JSON snapshot, debounced 30 s after
/// any box change and flushed when the page is hidden, guarded by an
/// optimistic `rev` counter that the rules enforce. On conflict the server
/// wins and the un-pushed local snapshot is stashed in syncMeta['backup'].
///
/// Budget (docs/topics/04_quota_and_perf.md): a push is 1 write and 0 reads; the pull
/// check runs at most once a day (plus on a conflict) and returns nothing,
/// billed as 1 read, when the server copy has not moved.
class Sync {
  static const _boxes = [
    'settingsBox',
    'coursesBox',
    'offshootBox',
    'marksBox',
  ];

  /// The boxes mirrored into users/{uid}. Caches of shared data never
  /// belong here (core/storage/cache_boxes.dart).
  @visibleForTesting
  static List<String> get syncedBoxes => _boxes;

  static late Box _meta; // uid, rev, last (last synced snapshot), backup
  static late DocumentReference<Map<String, dynamic>> _doc;
  static Timer? _debounce;

  /// Tests point Sync at a fake Firestore.
  @visibleForTesting
  static FirebaseFirestore? db;

  /// Tests: the code the next plain update fails with (the fake Firestore
  /// has no rules that throw a FirebaseException).
  @visibleForTesting
  static String? failUpdateWith;
  static FirebaseFirestore get _db => db ?? FirebaseFirestore.instance;
  static final List<StreamSubscription> _subs = [];

  /// True while syncMeta['backup'] holds offline edits a conflict replaced
  /// (SYNC-01): NoticeHost offers to restore them.
  static final ValueNotifier<bool> hasConflictBackup = ValueNotifier(false);

  static Box _box(String n) =>
      n == 'settingsBox' || n == 'marksBox' ? Hive.box(n) : Hive.box<Course>(n);

  /// Opens the sync metadata box and every synced box.
  static Future<void> openBoxes() async {
    _meta = await Hive.openBox('syncMeta');
    await Hive.openBox('settingsBox');
    await Hive.openBox<Course>('coursesBox');
    await Hive.openBox<Course>('offshootBox');
    await Hive.openBox('marksBox');
  }

  /// Empties every synced box and the sync metadata, for sign-out.
  static Future<void> clearLocal() async {
    for (final n in _boxes) {
      await _box(n).clear();
    }
    await _meta.clear();
    hasConflictBackup.value = false;
  }

  /// Call after openBoxes(), before basicStartup().
  static Future<void> init(String uid) async {
    if (_meta.get('uid') != uid) {
      await clearLocal();
      await clearAccountCaches();
      ScreenScore.resetAll();
      await _meta.put('uid', uid);
    }
    hasConflictBackup.value = _meta.containsKey('backup');
    _doc = _db.collection('users').doc(uid);
    final at = _meta.get('pulledAt') as int?;
    if (at == null ||
        DateTime.now().millisecondsSinceEpoch - at >=
            syncPullEvery.inMilliseconds) {
      await pull();
    }
    _dirty = snapshot() != _meta.get('last');
    if (_dirty) _debounce = Timer(syncPushDebounce, push);
    for (final n in _boxes) {
      _subs.add(
        _box(n).watch().listen((_) {
          _dirty = true;
          _debounce?.cancel();
          _debounce = Timer(syncPushDebounce, push);
        }),
      );
    }
    if (!_hooked) {
      _hooked = true;
      onPageHidden(() {
        if (_debounce?.isActive ?? false) {
          _debounce!.cancel();
          unawaited(push());
        }
      });
    }
  }

  static bool _hooked = false;

  /// Local changes not yet pushed: set by any write to a synced box,
  /// cleared once the server holds this snapshot. No encoding per call (the
  /// offline strip asks on every rebuild). False before sync has started.
  static bool get hasUnsynced {
    // Encodes only while flagged: a pull's own writes flag it too, and
    // this clears them.
    if (_dirty) {
      try {
        _dirty = snapshot() != _meta.get('last');
      } catch (_) {
        return false;
      }
    }
    return _dirty;
  }

  static bool _dirty = false;

  /// Pushes edits still waiting on the debounce (or flagged dirty), for
  /// sign-out: [stop] only cancels. Never throws; gives up after [timeout].
  static Future<void> flush({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!(_debounce?.isActive ?? false) && !_dirty) return;
    _debounce?.cancel();
    try {
      await push().timeout(timeout);
    } catch (e) {
      debugPrint('flush failed: $e');
    }
  }

  /// Cancels the listeners and any pending push.
  static Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _debounce?.cancel();
  }

  /// The synced boxes as one JSON string, compared with the last pushed one.
  static String snapshot() => jsonEncode({
    // 2: catalogue courses stored by id (course_link.dart).
    'format': 2,
    for (final n in _boxes)
      n: [
        for (final k in _box(n).keys) [k, _enc(_box(n).get(k))],
      ],
  });

  // Catalogue courses are stored by id; title and credits come from the
  // catalogue (core/storage/course_link.dart, docs/topics/02_data_sync_and_hive.md).
  static dynamic _enc(dynamic v) =>
      v is Course
          ? encodeCourse(v)
          : v is Evaluative
          ? v.toJson()
          : v is CourseConfig
          ? v.toJson()
          : v;

  static Course _course(Map m) => decodeCourse(m);

  /// Checks the server copy and applies it when newer. A device that has
  /// synced asks only for a copy with a higher rev, so an unchanged server
  /// sends nothing back (1 read, no 500 KB download); [full] reads it whole.
  static Future<void> pull({bool full = false}) async {
    _pullFailed = false;
    try {
      final int local = _meta.get('rev', defaultValue: 0);
      DocumentSnapshot<Map<String, dynamic>>? found;
      // A doc last pushed by an older app version has no uid field, so the
      // check cannot see its changes: read it whole at least once a week.
      final fullAt = _meta.get('fullAt') as int?;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (fullAt == null ||
          now - fullAt > syncFullReadEvery.inMilliseconds) {
        full = true;
      }
      if (!full && local > 0) {
        final q = await Perf.time(
          'sync.pull',
          () =>
              _db
                  .collection('users')
                  .where('uid', isEqualTo: _doc.id)
                  .where('rev', isGreaterThan: local)
                  .get(),
        );
        await _meta.put('pulledAt', DateTime.now().millisecondsSinceEpoch);
        if (q.docs.isEmpty) {
          if (snapshot() != _meta.get('last')) await _push();
          return;
        }
        found = q.docs.first;
      }
      final DocumentSnapshot<Map<String, dynamic>> s;
      if (found != null) {
        s = found;
      } else {
        s = await Perf.time('sync.pull', () => _doc.get());
        await _meta.put('fullAt', DateTime.now().millisecondsSinceEpoch);
      }
      await _meta.put('pulledAt', DateTime.now().millisecondsSinceEpoch);
      final cur = snapshot();
      final String? last = _meta.get('last');
      if (!s.exists) {
        await _push(); // new user: seed from local
        return;
      }
      final int rev = s.data()!['rev'];
      if (rev == _meta.get('rev', defaultValue: 0)) {
        if (cur != last) await _push();
        return;
      }
      // server wins; stash anything local that was never pushed
      if (last != null && cur != last) {
        await _meta.put('backup', cur);
        hasConflictBackup.value = true;
      }
      await apply(s.data()!['data'] as String);
      ScreenScore.instance.restore(s.data()!['use'], tierOf.keys);
      await _meta.putAll({'rev': rev, 'last': snapshot()});
      _dirty = false;
      // Local migrations (M1) on what the server sent; a change is a local
      // edit, pushed by the usual debounce.
      if (await runMigrations() > 0) {
        _dirty = true;
        _debounce?.cancel();
        _debounce = Timer(syncPushDebounce, push);
      }
    } catch (e) {
      quotaGuard.note(e);
      _pullFailed = true;
      TelemetryFunnels.errorCode('sync_err', e, stage: 'pull');
      debugPrint('pull failed: $e'); // offline: stay local
    }
  }

  /// The pull the live socket asks for when this account moved on another
  /// device. Never lets a pull race a push: it waits for a push in flight,
  /// and when local changes are still waiting it pushes them first (the rev
  /// check then settles any conflict the usual way) instead of pulling over
  /// them.
  static Future<void> pullLive() async {
    await _pushing?.catchError((Object _) {});
    if (hasUnsynced) {
      // The debounce stays armed: if this push fails, it (or page-hide)
      // still retries.
      await push();
    } else {
      await pull();
    }
    // Throws when nothing landed, so LiveHeads keeps the old `me` and the
    // next hello asks again.
    if (_pullFailed || hasUnsynced) throw StateError('live sync did not land');
  }

  static bool _pullFailed = false;

  /// The last account version the live socket saw, kept beside the rev so a
  /// cold launch can tell another device moved on while it was closed.
  static int? get liveMe => _meta.get('liveMe') as int?;
  static void setLiveMe(int v) => unawaited(_meta.put('liveMe', v));

  static Future<void>? _pushing;

  /// Writes the snapshot to Firestore unless it is unchanged since the last
  /// push. One at a time: a call during a push joins it.
  static Future<void> push() => _pushing ??= _push().whenComplete(
    () => _pushing = null,
  );

  /// Edits made while a push was writing [pushed] are not in it: keep them
  /// dirty and push again after the usual wait.
  static void _rearmIfEdited(String pushed) {
    if (snapshot() == pushed) return;
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(syncPushDebounce, push);
  }

  static Future<void> _push() async {
    if (quotaGuard.paused) return; // A5: stays dirty, pushed after cooldown
    try {
      final cur = snapshot();
      if (cur == _meta.get('last')) {
        _dirty = false;
        return;
      }
      // Screen scores ride on this write: never a write of their own.
      final use = ScreenScore.instance.export(tierOf.keys);
      int base = _meta.get('rev', defaultValue: 0);
      var fast = base > 0 && _meta.get('v1ok') == true;
      // After one transaction push on this device (which keeps the one-time
      // v1 copy), a push is a plain update the rules accept only as rev + 1:
      // 1 write, no read. A refusal means another device moved on first.
      if (fast) {
        try {
          await Perf.time(
            'sync.push.write',
            () async {
              final f = failUpdateWith;
              if (f != null) {
                failUpdateWith = null;
                throw FirebaseException(plugin: 'cloud_firestore', code: f);
              }
              return _doc.update({
                'rev': base + 1,
                'uid': _doc.id,
                'data': cur,
                if (use != null) 'use': use,
                'updatedAt': FieldValue.serverTimestamp(),
              });
            },
          );
          Perf.markWrite('sync.push.write');
          await _meta.putAll({'rev': base + 1, 'last': cur});
          _dirty = false;
          LiveHeads.pokeMe();
          _rearmIfEdited(cur);
        } on FirebaseException catch (e) {
          if (e.code == 'not-found') {
            // The doc is gone: recreate it once through the first-push
            // transaction, from rev 0.
            base = 0;
            fast = false;
            await _meta.putAll({'rev': 0, 'v1ok': false});
          } else if (e.code == 'permission-denied') {
            final s = await _doc.get();
            final server = (s.data()?['rev'] as num?)?.toInt() ?? 0;
            if (server != base) {
              await pull(full: true); // another device moved on
            } else {
              // Not a conflict: leave it dirty, retry on the next local
              // change (no loop, no pull).
              debugPrint('push denied at rev $base; retried on next change');
            }
            return;
          } else {
            rethrow;
          }
        }
        if (fast) return;
      }
      final newRev = await _db.runTransaction<int?>((tx) async {
        final s = await tx.get(_doc);
        Perf.mark('sync.push.read');
        final int serverRev = (s.data()?['rev'] as num?)?.toInt() ?? 0;
        if (serverRev != base) return null; // conflict
        // The last whole-course snapshot is kept once, so the move to
        // courses stored by id can be undone (docs/topics/02_data_sync_and_hive.md).
        final String? old = s.data()?['data'];
        final v1 =
            s.data()?['v1'] ??
            (old != null && !old.contains('"format":2') ? old : null);
        tx.set(_doc, {
          'rev': base + 1,
          'uid': _doc.id,
          'data': cur,
          if (use != null) 'use': use,
          if (v1 != null) 'v1': v1,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)); // keeps `prefs` (B1)
        Perf.markWrite('sync.push.write');
        return base + 1;
      });
      if (newRev == null) {
        await pull(full: true);
        return;
      }
      await _meta.putAll({'rev': newRev, 'last': cur, 'v1ok': true});
      _dirty = false;
      LiveHeads.pokeMe();
      _rearmIfEdited(cur);
    } catch (e) {
      quotaGuard.note(e);
      TelemetryFunnels.errorCode('sync_err', e, stage: 'push');
      debugPrint('push failed: $e'); // retried on next change/launch
    }
  }

  /// Puts back the offline edits a conflict stashed (SYNC-01) and pushes
  /// them over the server copy as rev + 1. False when there is no backup or
  /// it does not apply (the backup is then kept).
  static Future<bool> restoreConflictBackup() async {
    final String? b = _meta.get('backup');
    if (b == null) {
      hasConflictBackup.value = false;
      return false;
    }
    try {
      await apply(b);
    } catch (e) {
      TelemetryFunnels.errorCode('sync_err', e, stage: 'restore');
      debugPrint('restore failed: $e');
      return false;
    }
    await _meta.delete('backup');
    hasConflictBackup.value = false;
    _dirty = true;
    _debounce?.cancel();
    await push();
    return true;
  }

  /// Drops the stashed offline edits: the server copy stays.
  static Future<void> dismissConflictBackup() async {
    await _meta.delete('backup');
    hasConflictBackup.value = false;
  }

  /// Parses a snapshot and checks it actually looks like one, so a stray file
  /// can't silently wipe every box. Returns {boxName: rowCount} for confirmation.
  static Map<String, int> validate(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map) {
      throw const FormatException('File is not a JSON object');
    }
    final counts = <String, int>{
      for (final n in _boxes)
        if (decoded[n] is List) n: (decoded[n] as List).length,
    };
    if (counts.isEmpty) {
      throw const FormatException(
        'No settingsBox, coursesBox or offshootBox found in this file',
      );
    }
    return counts;
  }

  /// Also used by the "Import" dialogs. Boxes absent from [json] are left
  /// untouched rather than cleared.
  static Future<void> apply(String json) async {
    validate(json);
    final data = Map<String, dynamic>.from(jsonDecode(json));
    // Decode every box before clearing any: a bad row must throw while the
    // local data is still intact (BRK-004), not after a clear.
    final decoded = <String, Map<dynamic, dynamic>>{
      for (final n in _boxes)
        if (data[n] is List)
          n: {
            for (final r in data[n] as List)
              r[0]: n == 'settingsBox'
                  ? r[1]
                  : n == 'marksBox'
                      ? marksFromJson(Map.from(r[1]))
                      : _course(Map.from(r[1])),
          },
    };
    for (final e in decoded.entries) {
      final box = _box(e.key);
      await box.clear();
      if (box is Box<Course>) {
        await box.putAll(e.value.cast<dynamic, Course>());
      } else {
        await box.putAll(e.value);
      }
    }
  }
}

import 'dart:math' as math;

import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:hive_ce/hive.dart';

/// The ids whose scores sync in `users/{uid}.use`. Fixed: the users rules list
/// the same ids (test/rules/parity.test.mjs). A new module is not synced until
/// it is added here and in `firestore/rules/16_user_data.rules`.
const useKeys = <String>{
  'calendar',
  'marks',
  'more',
  'settings',
  'stats',
  'admin',
  'contribute',
  'import',
  'offshoot',
  'resources',
  'reviews',
  'roles',
  'setup',
  'tour',
};

/// How much each screen (a module id) is used on this device: `{s, t}` per
/// screen, kept in `deviceBox` under `use.<id>`. A visit adds 1 to a score
/// that halves every 7 days. Device only; nothing is sent (0 Firestore).
class ScreenScore {
  ScreenScore({
    required Map? Function() load,
    required void Function(String key, Map value) save,
    int Function()? nowMs,
  }) : _load = load,
       _save = save,
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Scores in `deviceBox`. The box is cleared on sign-out.
  factory ScreenScore.onDevice() => ScreenScore(
    load:
        () =>
            Hive.isBoxOpen(deviceBoxName)
                ? Hive.box(deviceBoxName).toMap()
                : null,
    save: (k, v) {
      if (Hive.isBoxOpen(deviceBoxName)) Hive.box(deviceBoxName).put(k, v);
    },
  );

  static final ScreenScore instance = ScreenScore.onDevice();

  /// Count a visit to [id] (a module id, never a URL or course id).
  static void visit(String id) => instance.add(id);

  static const _prefix = 'use.';
  static const _writeEvery =
      60000; // ms; at most one Hive write a minute per id

  final Map? Function() _load;
  final void Function(String, Map) _save;
  final int Function() _now;
  Map<String, ({double s, int t})>? _mem;
  final _wrote = <String, int>{};

  int get _today => _now() ~/ 86400000;

  /// Forget what was read and written (account switch).
  static void resetAll() => instance.reset();
  void reset() {
    _mem = null;
    _wrote.clear();
  }

  /// Not latched while the store is unavailable (box not open yet).
  Map<String, ({double s, int t})> get _scores {
    if (_mem != null) return _mem!;
    final d = _load();
    if (d == null) return {};
    return _mem = {
      for (final e in d.entries)
        if (e.key is String &&
            (e.key as String).startsWith(_prefix) &&
            e.value is Map)
          (e.key as String).substring(_prefix.length): (
            s: ((e.value as Map)['s'] as num?)?.toDouble() ?? 0,
            t: ((e.value as Map)['t'] as num?)?.toInt() ?? 0,
          ),
    }..removeWhere((_, v) => !v.s.isFinite || v.s <= 0);
  }

  double _decayed(({double s, int t}) e) {
    final d = _today - e.t;
    return d <= 0 ? e.s : e.s * math.pow(0.5, d / 7);
  }

  /// True once any screen has been scored on this device.
  bool get seen => _scores.isNotEmpty;

  /// The decayed score of [id] today (0 when never visited).
  double score(String id) {
    final e = _scores[id];
    return e == null ? 0 : _decayed(e);
  }

  void add(String id) {
    final e = (s: score(id) + 1, t: _today);
    _scores[id] = e;
    final now = _now();
    if (now - (_wrote[id] ?? -_writeEvery) >= _writeEvery) {
      _wrote[id] = now;
      _save('$_prefix$id', {'s': e.s, 't': e.t});
    }
  }

  /// Scores for the users/{uid} push: the decayed score x100 as an int for
  /// each of [ids] (the fixed screen list), plus `at` (epoch day). Null when
  /// nothing is scored. Device scores are not changed.
  Map<String, int>? export(Iterable<String> ids) {
    final m = <String, int>{
      for (final id in ids)
        if (useKeys.contains(id) && score(id) >= 0.01)
          id: (score(id) * 100).round().clamp(1, 100000),
    };
    return m.isEmpty ? null : {...m, 'at': math.max(0, _today)};
  }

  /// Restore scores read from the server on a device that has none. Unknown
  /// ids and bad values are skipped; a no-op once this device has scores.
  void restore(Object? use, Iterable<String> ids) {
    if (use is! Map || seen) return;
    final at = use['at'];
    if (at is! int) return;
    for (final id in ids) {
      if (!useKeys.contains(id)) continue;
      final v = use[id];
      if (v is! int || v <= 0 || v > 100000) continue;
      _scores[id] = (s: v / 100, t: at);
      _save('$_prefix$id', {'s': v / 100, 't': at});
    }
  }

  /// Ids with a decayed score above [min], highest first, at most [n].
  List<String> top(int n, {double min = 0}) {
    final r = [
      for (final id in _scores.keys)
        if (score(id) > min) id,
    ]..sort((a, b) => score(b).compareTo(score(a)));
    return r.take(n).toList();
  }
}

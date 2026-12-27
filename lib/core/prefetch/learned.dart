import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/platform/online.dart' as net;
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:cgpa_calculator/core/usage/user_habits.dart'
    show habitDefaultsKey;
import 'package:hive_ce/hive.dart';

// The tunable defaults of learned selection (C3). One place.

/// A screen is likely when its decayed score is at least this (about one
/// visit in the last week).
const likelyScore = 0.5;

/// ... or when it is among this many best-scored screens of its tier.
const likelyTop = 8;

/// A saved marker is trusted this long; past it the job runs once more (its
/// own cache then decides whether to read).
const markerTrust = Duration(days: 1);

/// `deviceBox` flag: the first run's everything-once has happened.
const seededKey = 'usage_seeded';

/// The screen (module id) a job belongs to: its id up to the first ':'.
String screenOfJob(String jobId) => jobId.split(':').first;

/// Which jobs run this session. First run: all. After: cheap jobs, jobs of a
/// likely screen, and jobs of the open screen, each only if its marker moved
/// since the job last ran. Everything else loads when its screen opens.
class LearnedSelect {
  LearnedSelect({
    required this.scores,
    required this.tiers,
    required this.head,
    Object? Function(String)? get,
    void Function(String, Object)? put,
    int Function()? nowMs,
    bool Function()? live,
    bool Function()? online,
    this.open,
    Set<String>? coldStartPrior,
  }) : _live = live ?? (() => versionsLive),
       _online = online ?? (() => net.isOnline),
       _get = get ?? _deviceGet,
       _put = put ?? _devicePut,
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _priorOverride = coldStartPrior;

  /// On this device, for [campus]: the head comes from the saved copy.
  factory LearnedSelect.onDevice(
    Map<String, int> tiers,
    String campus, {
    String? open,
  }) => LearnedSelect(
    scores: ScreenScore.instance,
    tiers: tiers,
    head:
        () => peekCache<Head?>(
          'head|$campus',
          (v) => v == null ? null : Head.fromMap(v as Map),
        ),
    open: open,
  );

  final ScreenScore scores;

  /// Screen id to its tier (taps from Home).
  final Map<String, int> tiers;
  final Head? Function() head;

  /// The screen open now, if any: its jobs count as likely.
  final String? open;
  final Object? Function(String) _get;
  final void Function(String, Object) _put;
  final int Function() _now;

  /// Whether the saved head is known current (the live socket is up): when
  /// not, a saved marker proves nothing and each store's own max age decides.
  final bool Function() _live;
  final bool Function() _online;
  final Set<String>? _priorOverride;

  /// Module IDs seeded from `GET /learn/defaults/<campus>` (7D).
  late final Set<String> coldStartPrior = () {
    if (_priorOverride != null) return _priorOverride;
    final raw = _get(habitDefaultsKey);
    if (raw is! Map || raw['screens'] is! List) return const <String>{};
    final out = <String>{};
    for (final s in raw['screens'] as List) {
      if (s is! String || s.isEmpty) continue;
      final seg =
          s
              .toLowerCase()
              .split('?')
              .first
              .split('/')
              .where((p) => p.isNotEmpty)
              .firstOrNull;
      if (seg != null && seg.isNotEmpty) out.add(seg);
    }
    return out;
  }();

  static Object? _deviceGet(String k) =>
      Hive.isBoxOpen(deviceBoxName) ? Hive.box(deviceBoxName).get(k) : null;
  static void _devicePut(String k, Object v) {
    if (Hive.isBoxOpen(deviceBoxName)) Hive.box(deviceBoxName).put(k, v);
  }

  // The flag alone: a visit to Home is scored before this is built.
  late final bool firstRun = _get(seededKey) != true;

  /// Call when the first-run pass is done.
  void markSeeded() => _put(seededKey, true);

  late final Set<String> _likely = () {
    // 7A + 7D: returning users rely on personal ScreenScore (skipping
    // non-cheap modules with near-zero score); fresh devices with no scores
    // yet seed initial priority from campus cold-start defaults.
    if (!scores.seen && coldStartPrior.isNotEmpty) {
      return {...coldStartPrior};
    }
    final out = <String>{
      for (final id in scores.top(1000))
        if (scores.score(id) >= likelyScore) id,
    };
    final byTier = <int, List<String>>{};
    for (final id in scores.top(1000, min: 0)) {
      byTier.putIfAbsent(tiers[id] ?? 2, () => []).add(id);
    }
    for (final l in byTier.values) {
      out.addAll(l.take(likelyTop));
    }
    return out;
  }();

  bool likely(String screen) => screen == open || _likely.contains(screen);

  String _mk(DataJob j) => 'jm.${j.id}';

  /// True when [j] has a marker, the head still shows the value saved when
  /// the job last ran, and that was less than [markerTrust] ago.
  bool unmoved(DataJob j) {
    final path = j.markerPath;
    if (path == null || !_live()) return false;
    final cur = head()?.version(path), saved = _get(_mk(j));
    if (cur == null || saved is! Map) return false;
    final at = (saved['t'] as num?)?.toInt() ?? 0;
    return saved['m'] == cur && _now() - at < markerTrust.inMilliseconds;
  }

  /// Remember the marker [j] ran against.
  void ran(DataJob j) {
    if (!_online() || !_live()) return; // stale or empty data proves nothing
    final cur = j.markerPath == null ? null : head()?.version(j.markerPath!);
    if (cur != null) _put(_mk(j), {'m': cur, 't': _now()});
  }

  /// True when [j] is left out this session.
  bool leftOut(DataJob j) {
    if (firstRun) return false;
    // Cheap jobs ignore the score (the timetable job also feeds Marks), but
    // still wait for their marker.
    if (!j.cheap && !likely(screenOfJob(j.id))) return true;
    return unmoved(j);
  }
}

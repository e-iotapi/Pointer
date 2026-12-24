import 'dart:async';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/load/quota_guard.dart';
import 'package:cgpa_calculator/core/prefetch/learned.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timings.dart';
import 'package:flutter/widgets.dart';

/// What the session's prefetch does after it ran (C4): a marker that moves
/// re-queues the job that ran against it, and a new grant runs the jobs of
/// its new reach. Never a loop: a job's marker is noted before it runs, so a
/// job runs at most once per marker move, and a failure waits for the next.
///
/// Socket down (no URL, or three failed connects): nothing moves a marker,
/// so every [recheckEvery] (`headMaxAge`) while the app is in front, the head
/// is read again (one read, via the Worker first) and the same check runs.
class LiveRunner {
  LiveRunner({
    required this.jobs,
    required this.sel,
    required this.ready,
    Listenable? moved,
    Listenable? roles,
    String? Function()? open,
    bool Function()? foreground,
    bool Function()? socketDown,
    Future<void> Function()? recheck,
    this.debounce = const Duration(seconds: 1),
    this.recheckEvery = headMaxAge,
    this.gap = const Duration(milliseconds: 400),
  }) : _moved = moved ?? liveMoved,
       _roles = roles ?? myRoles,
       _open = open,
       _foreground = foreground ?? _inFront,
       _socketDown = socketDown ?? (() => LiveHeads.gaveUp || liveUrl.isEmpty),
       _recheck = recheck;

  /// The session's jobs as they are now (asked again when the roles change).
  final List<DataJob> Function() jobs;
  final LearnedSelect sel;

  /// Completes when the first run is over: nothing here starts before it.
  final Future<void> ready;
  final Duration debounce, recheckEvery, gap;
  final Listenable _moved, _roles;
  final String? Function()? _open;
  final bool Function() _foreground, _socketDown;
  final Future<void> Function()? _recheck;

  final _at = <String, int?>{}; // the marker each job last ran against
  final _known = <String>{};
  Timer? _debounce, _poll;
  var _busy = false, _again = false, _stopped = false;

  static bool _inFront() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  int? _marker(DataJob j) =>
      j.markerPath == null ? null : sel.head()?.version(j.markerPath!);

  /// Note a job's run (the first run's `onDone`): its marker is now current.
  void ran(DataJob j) {
    sel.ran(j);
    _at[j.id] = _marker(j);
  }

  void start() {
    for (final j in jobs()) {
      _known.add(j.id);
      _at[j.id] = _marker(j);
    }
    _moved.addListener(_onMoved);
    _roles.addListener(_onRoles);
    _poll = Timer.periodic(recheckEvery, (_) => unawaited(_tick()));
  }

  void stop() {
    _stopped = true;
    _moved.removeListener(_onMoved);
    _roles.removeListener(_onRoles);
    _debounce?.cancel();
    _poll?.cancel();
  }

  void _onMoved() {
    _debounce?.cancel();
    _debounce = Timer(debounce, () => unawaited(_check()));
  }

  Future<void> _tick() async {
    if (_stopped || !_foreground() || !_socketDown()) return;
    try {
      await _recheck?.call();
    } on Object catch (e) {
      debugPrint('head recheck: $e');
    }
    await _check();
  }

  bool _likely(DataJob j) {
    final s = screenOfJob(j.id);
    return j.cheap || sel.likely(s) || s == _open?.call();
  }

  /// Jobs whose marker moved since they ran, in tier order, if their screen
  /// is likely or open (cheap ones always).
  Future<void> _check() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      await ready;
      do {
        _again = false;
        final due = <(DataJob, int)>[];
        for (final j in jobs()) {
          final cur = _marker(j);
          if (cur != null &&
              _at.containsKey(j.id) &&
              cur != _at[j.id] &&
              _likely(j)) {
            due.add((j, cur));
          }
        }
        due.sort((a, b) => a.$1.tier.compareTo(b.$1.tier));
        for (final (j, cur) in due) {
          if (backgroundPaused) break; // left due for the next move
          _at[j.id] = cur;
          await _run(j);
        }
      } while (_again && !_stopped);
    } finally {
      _busy = false;
    }
  }

  Future<void> _run(DataJob j) async {
    if (backgroundPaused) return; // quota cooldown or calm (A5, A6)
    try {
      await j.run();
      sel.ran(j);
    } on Object catch (e) {
      quotaGuard.note(e);
      debugPrint('live job ${j.id}: $e'); // waits for the next move
    }
  }

  // A grant: the jobs of the new reach run once, in tier order.
  void _onRoles() => unawaited(() async {
    await ready;
    final fresh = [
      for (final j in jobs())
        if (_known.add(j.id)) j,
    ]..sort((a, b) => a.tier.compareTo(b.tier));
    for (final j in fresh) {
      if (_stopped) return;
      if (backgroundPaused) {
        _known.remove(j.id); // runs on the next grant once unpaused
        continue;
      }
      _at[j.id] = _marker(j);
      await _run(j);
      if (j.tier == 4) await Future<void>.delayed(gap);
    }
  }());
}

/// The marker for [path] on [campus], read from the saved head
/// (no read).
int? savedMarker(String campus, String path) => peekCache<Head?>(
  'head|$campus',
  (v) => v == null ? null : Head.fromMap(v as Map),
)?.version(path);

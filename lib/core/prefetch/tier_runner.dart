import 'dart:async';

import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/prefetch/prefetch.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';

/// One piece of shared data a module warms. [tier] is the load level (2, 3
/// or 4; level 1 is already local). [markerPath] is the `Paths.*` marker that
/// says when the data moved; [cheap] marks Worker-served data and the
/// personal doc (they always run once gating is on, C3).
class DataJob {
  const DataJob(
    this.id,
    this.tier,
    this.run, {
    this.markerPath,
    this.cheap = false,
  });
  final String id;
  final int tier;
  final String? markerPath;
  final bool cheap;
  final Future<Object?> Function() run;
}

/// What a module's jobs read when the run starts: the roles and campus as
/// they are then.
class DataCtx {
  const DataCtx(this.campus, this.roles, this.taking, this.term, this.me);
  final String campus;
  final RoleStore roles;
  final List<String> taking;
  final String term;
  final MyRoles me;

  /// Null before sign-in (no campus or no role store): nothing to warm.
  static DataCtx? now() {
    final campus = viewCampus(), roles = roleStore;
    if (campus == null || roles == null) return null;
    return DataCtx(
      campus,
      roles,
      takingNow().toList()..sort(),
      currentTerm(DateTime.now()),
      myRoles.value,
    );
  }
}

/// [jobs] as levels 2..4 (always three, as before), the jobs of a level in
/// the order given. [unmoved] drops a job; [onDone] hears each job that
/// finished. [first] (job ids) go in a leading level of their own, so the
/// open screen's data is ahead of the tiers.
List<PrefetchLevel> levelsOf(
  List<DataJob> jobs, {
  bool Function(DataJob)? unmoved,
  Set<String> first = const {},
  void Function(DataJob)? onDone,
}) {
  final keep = [
    for (final j in jobs)
      if (!(unmoved?.call(j) ?? false)) j,
  ];
  PrefetchLevel of(Iterable<DataJob> js) => [
    for (final j in js) () => j.run().then((_) => onDone?.call(j)),
  ];
  return [
    if (keep.any((j) => first.contains(j.id)))
      of(keep.where((j) => first.contains(j.id))),
    for (final t in const [2, 3, 4])
      of(keep.where((j) => j.tier == t && !first.contains(j.id))),
  ];
}

/// Holds the ids the open screen wants first, then runs the jobs.
class TierRunner {
  final _first = <String>{};

  /// The open screen's jobs go ahead of the tiers (call before the run
  /// builds its levels).
  void prioritise(Iterable<String> jobIds) => _first.addAll(jobIds);

  Future<void> run(
    List<DataJob> jobs, {
    bool Function(DataJob)? unmoved,
    void Function(DataJob)? onDone,
    Duration delay = const Duration(seconds: 2),
    Duration gap = const Duration(milliseconds: 400),
    bool Function()? online,
    Stream<bool>? onlineChanges,
  }) => runPrefetch(
    jobs.isEmpty
        ? const []
        : levelsOf(jobs, unmoved: unmoved, first: _first, onDone: onDone),
    delay: delay,
    gap: gap,
    online: online,
    onlineChanges: onlineChanges,
  );
}

/// The session's runner.
final dataRunner = TierRunner();

/// Runs [jobs] with `runPrefetch`'s mechanics (delay, wait offline, a gap
/// between jobs of the last level, failures dropped).
Future<void> runDataJobs(
  List<DataJob> jobs, {
  bool Function(DataJob)? unmoved,
  Duration delay = const Duration(seconds: 2),
  Duration gap = const Duration(milliseconds: 400),
  bool Function()? online,
  Stream<bool>? onlineChanges,
}) => TierRunner().run(
  jobs,
  unmoved: unmoved,
  delay: delay,
  gap: gap,
  online: online,
  onlineChanges: onlineChanges,
);

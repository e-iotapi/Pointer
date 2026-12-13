import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/core/prefetch/prefetch.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';

/// Every module's data jobs for the signed-in user (empty before sign-in),
/// built when the run starts so they read the roles and campus as they are
/// then.
List<DataJob> dataJobs([List<FeatureModule>? mods]) {
  final ctx = DataCtx.now();
  if (ctx == null) return const [];
  return [
    for (final m in mods ?? modules)
      if (m.dataJobs case final jobs?) ...jobs(ctx),
  ];
}

/// Levels 2-4 of [dataJobs] (level 1 is already local); empty before
/// sign-in.
List<PrefetchLevel> prefetchLevels([List<FeatureModule>? mods]) {
  final jobs = dataJobs(mods);
  return jobs.isEmpty ? const [] : levelsOf(jobs);
}

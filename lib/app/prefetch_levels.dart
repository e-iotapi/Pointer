import 'dart:async';

import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/screen_observer.dart';
import 'package:cgpa_calculator/app/tier_map.g.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/prefetch/live_runner.dart';
import 'package:cgpa_calculator/core/prefetch/learned.dart';
import 'package:cgpa_calculator/core/prefetch/prefetch.dart';
import 'package:cgpa_calculator/core/platform/online.dart' show isOnline;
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

/// How long the run waits for the live socket's hello (it carries the head)
/// before it judges markers by the saved head.
const helloWait = Duration(seconds: 3);

/// The session's prefetch, learned (C3): first run everything, after that the
/// likely screens' jobs whose marker moved, the open screen's first. Waits up
/// to [helloWait] for the live head when the socket is configured.
Future<void> runLearnedPrefetch({
  List<FeatureModule>? mods,
  LearnedSelect? select,
  Duration delay = const Duration(seconds: 2),
  bool Function()? online,
}) async {
  final jobs = dataJobs(mods);
  if (jobs.isEmpty) return;
  final sel =
      select ??
      LearnedSelect.onDevice(tierOf, DataCtx.now()!.campus, open: openScreen);
  if (!sel.firstRun) {
    dataRunner.prioritise([
      for (final j in jobs)
        if (screenOfJob(j.id) == sel.open) j.id,
    ]);
    if (liveUrl.isNotEmpty) {
      for (var i = 0; i < 30 && !versionsLive; i++) {
        await Future<void>.delayed(helloWait ~/ 30);
      }
    }
  }
  final done = Completer<void>();
  _live?.stop();
  final live = _live = LiveRunner(
    jobs: dataJobs,
    sel: sel,
    ready: done.future,
    open: () => openScreen,
    recheck: () async {
      if (DataCtx.now() case final c?) await headFor(c.campus, awaitStale: true);
    },
  )..start();
  var ok = 0;
  try {
    await dataRunner.run(
      jobs,
      unmoved: sel.leftOut,
      onDone: (j) {
        ok++;
        live.ran(j);
      },
      delay: delay,
    );
    // Only a run that was online and got something counts as the first.
    if (sel.firstRun && ok > 0 && (online ?? () => isOnline)()) {
      sel.markSeeded();
    }
  } finally {
    done.complete();
  }
}

LiveRunner? _live; // the session's, after the first run (C4)

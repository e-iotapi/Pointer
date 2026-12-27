import 'dart:async';

import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/tier_map.g.dart';
import 'package:cgpa_calculator/core/platform/online.dart' as net;
import 'package:cgpa_calculator/core/platform/tiers_done.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart' show myCampus;
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/usage/user_habits.dart';
import 'package:flutter/foundation.dart' show Listenable;

/// After the first frame and [delay], loads each module's deferred code a
/// tier at a time (tier 1, then 2, ...; the libraries of one tier together),
/// so a tap finds its screen already here. A failed load is dropped: the tap
/// that needs it loads it again (and shows Retry). Offline it does nothing.
/// Grant-gated modules ([grantGated]) wait for [rolesReady] and load only
/// when [hasGrant] says so, so everyone else never downloads them.
/// A screen tapped early joins the load in flight ([DeferredLib.load] is
/// shared).
Future<void> loadTiers({
  List<FeatureModule>? mods,
  Future<void>? rolesReady,
  bool Function()? hasGrant,
  Listenable? rolesChanged,
  Duration delay = const Duration(seconds: 2),
  bool Function()? online,
}) async {
  await Future<void>.delayed(delay);
  if (!(online ?? () => net.isOnline)()) return;
  // 7D: on a fresh device, fetch campus cold-start defaults once in the
  // background (0 Firestore reads; silent no-op if Worker URL is unset).
  if (myCampus case final campus?) {
    unawaited(
      userHabits
          .seedColdStartDefaults(campus)
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }
  final withLib = [
    for (final m in mods ?? modules)
      if (m.lib != null && tierOf.containsKey(m.id)) m,
  ];
  final tiers = {for (final m in withLib) tierOf[m.id]!}.toList()..sort();
  for (final t in tiers) {
    final here = [
      for (final m in withLib)
        if (tierOf[m.id] == t) m,
    ];
    // Only grant-gated modules wait for the roles: the rest start at once.
    Future<void> gated(FeatureModule m) async {
      try {
        await rolesReady;
      } catch (_) {}
      if ((hasGrant ?? () => myRoles.value.privileged)()) {
        await m.lib!.load().then((_) {}, onError: (Object _) {});
      }
    }

    await Future.wait([
      for (final m in here)
        grantGated.contains(m.id)
            ? gated(m)
            : m.lib!.load().then((_) {}, onError: (Object _) {}),
    ]);
  }
  // A grant that arrives later (a live roles frame) starts the gated loads
  // too, so the Admin screens are here without a restart (C4).
  final has = hasGrant ?? () => myRoles.value.privileged;
  final changed = rolesChanged ?? myRoles;
  for (final m in withLib) {
    if (!grantGated.contains(m.id)) continue;
    void again() {
      if (!has()) return;
      changed.removeListener(again);
      m.lib!.load().then((_) {}, onError: (Object _) {});
    }

    changed.addListener(again);
    again();
  }
  tiersDone(); // the perf script's "fully loaded" mark
}

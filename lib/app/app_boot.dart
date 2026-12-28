import 'package:cgpa_calculator/core/env/app_env.dart';
import 'package:firebase_core/firebase_core.dart';

/// The Firebase project for [env]. The emulators hold one project's data
/// per id: the seed's, or a parallel E2E worker's own
/// (tools/e2e/specs/helpers.mjs).
FirebaseOptions selectFirebaseOptions({
  required AppEnv env,
  required FirebaseOptions staging,
  required FirebaseOptions prod,
  String? emulatorProjectId,
}) =>
    env == AppEnv.staging
        ? staging
        : env == AppEnv.emulator
        ? prod.copyWith(projectId: emulatorProjectId ?? 'demo-pointer')
        : prod;

/// A known view campus opens the live socket after the first frame; none
/// waits for roles first (BRK-011).
bool shouldOpenLiveImmediately(String? campus) => campus != null;

/// The live hub for [campus]; an owner with no campus takes any hub, since
/// grants and roles frames reach every campus (BRK-011).
String liveHubCampusFor(String? campus) => campus ?? 'goa';

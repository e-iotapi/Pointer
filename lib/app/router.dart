import 'package:cgpa_calculator/core/settings/home_state.dart';

import 'package:cgpa_calculator/app/role_paths.dart';
import 'package:cgpa_calculator/app/router_ref.dart';
import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/app/screen_observer.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/shared/sheets/rep_profile.dart';
import 'package:cgpa_calculator/features/settings/settings_page.dart';
import 'package:cgpa_calculator/home_page.dart';
import 'package:cgpa_calculator/features/setup/owner_setup_page.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

export 'package:cgpa_calculator/app/routes.dart';
export 'package:cgpa_calculator/app/admin_module.dart'
    show loadAdmin, prefetchPresidentPages;
export 'package:cgpa_calculator/app/deferred.dart';

/// Every screen is nested under Home, so a deep link still has Home beneath
/// it and Back behaves exactly as the old pushed routes did.
final GoRouter appRouter = _scored(
  appRouterRef = GoRouter(
    routes: appRoutes,
    refreshListenable: Listenable.merge([profileDue, ownerSetupDue, myRoles]),
    redirect: (_, s) {
      leaveRoleOutside(s.matchedLocation);
      return profileGate(s.matchedLocation) ?? movedPath(s.uri);
    },
    errorBuilder: (_, _) => const NotFoundPage(),
  ),
);

/// Counts each screen the person opens (device only, see `screen_score.dart`)
/// and sends an anonymous `screen_view` (`telemetry_hooks.dart`).
GoRouter _scored(GoRouter r) {
  // Telemetry listens first: its `returning` is read before this visit is scored.
  attachTelemetryRouter(r);
  scoreScreens(r, screenIds(modules, appRoutes));
  return r;
}

/// Where an old or bare address now lives: `/` opens the last tab, and the
/// pages More opens moved under `/more` (owner, 2026-10-06).
String? movedPath(Uri uri) {
  final path = uri.path;
  if (path == Routes.home) return Routes.tab(selectedprofile);
  // The Past semesters pages are gone: the Calendar shows the previous semester.
  if (path == '/more/semesters' || path.startsWith('/more/semesters/')) {
    return Routes.calendar;
  }
  for (final p in _underMore) {
    if (path == p || path.startsWith('$p/')) {
      return Routes.more + _resourcesPath(uri.toString());
    }
  }
  return null;
}

const _underMore = [
  '/resources',
  '/leaderboard',
  '/contribute',
  '/representatives',
  '/reviews',
];

/// Resources dropped `degree/` and `course/` from its paths.
String _resourcesPath(String s) =>
    s.replaceFirst(RegExp(r'^/resources/(degree|course)/'), '/resources/');

/// RepProfile comes first after an appointment (§16.3 fix 8): while it is
/// due, every location resolves to it.
/// A non-BITS owner sets campus and batch before anything else (§10.21).
String? profileGate(String location) {
  if (ownerSetupDue.value) {
    return location == Routes.ownerSetup ? null : Routes.ownerSetup;
  }
  return profileDue.value && location != Routes.welcome ? Routes.welcome : null;
}

/// Every route of the app, for the router in `main.dart`.
final List<RouteBase> appRoutes = [
  GoRoute(
    path: Routes.home,
    pageBuilder: (_, _) => _homePage(null),
    routes: [
      GoRoute(
        path: 'welcome',
        // The profile page is a role holder's: a revoke while it is open
        // sends the person Home (BRK-012).
        redirect:
            (_, _) =>
                roleStore == null || !myRoles.value.privileged
                    ? Routes.home
                    : null,
        builder: (_, _) => const RepProfilePage(onSignOut: signOut),
      ),
      ...modules.expand((m) => m.routes),
    ],
  ),
  for (final (path, profile) in Routes.tabs)
    GoRoute(path: path, pageBuilder: (_, _) => _homePage(profile)),
];

/// Home under every route, one page whatever the tab: the same key keeps
/// it (and its state) when the tab's path changes.
Page<void> _homePage(int? profile) => MaterialPage(
  key: const ValueKey('home'),
  child: MyHomePage(title: 'Pointer', profile: profile),
);

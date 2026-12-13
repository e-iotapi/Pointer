import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/roles/activity_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/contacts.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/sheets/rep_profile.dart';
import 'package:cgpa_calculator/features/roles/role_switch_page.dart';
import 'package:go_router/go_router.dart';

List<DataJob> _jobs(DataCtx c) {
  final contacts = contactStore!, campus = c.campus;
  return [
    DataJob(
      'roles:directory',
      2,
      () => contacts.directory(campus),
      markerPath: Paths.reps,
    ),
    // Last updated on Representatives and the course page (B4).
    DataJob('roles:activity', 2, () => ActivityStore(c.roles.db).of(campus)),
    for (final x in c.taking)
      DataJob('roles:offer:$x', 2, () async {
        // A course with a CR needs no volunteer offer.
        final people = await contacts.directory(campus);
        final now = DateTime.now();
        final hasCr = people.any(
          (p) => p
              .liveAt(now)
              .any((r) => r.role == GrantRole.course && r.scope == x),
        );
        return hasCr ? null : contacts.myOffer(campus, x);
      }),
    DataJob('roles:publicContact', 2, c.roles.publicContact, cheap: true),
  ];
}

/// Working as: the role switch page, for owners and live grants. (`/welcome`
/// stays in `router.dart`: its Sign out button is Settings'.)
final rolesModule = FeatureModule(
  id: 'roles',
  dataJobs: _jobs,
  routes: [
    GoRoute(
      path: 'roles',
      redirect: (_, _) => myRoles.value.privileged ? null : Routes.home,
      builder: (_, _) => const RoleSwitchPage(),
    ),
  ],
  bare: {
    Routes.welcome: (_, _) => const RepProfilePage(),
    Routes.roles: (_, _) => const RoleSwitchPage(),
  },
);

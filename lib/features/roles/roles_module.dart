import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/roles/rep_profile.dart';
import 'package:cgpa_calculator/features/roles/role_switch_page.dart';
import 'package:go_router/go_router.dart';

/// Working as: the role switch page, for owners and live grants. (`/welcome`
/// stays in `router.dart`: its Sign out button is Settings'.)
final rolesModule = FeatureModule(
  id: 'roles',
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
    Routes.openAs: (_, _) => const RoleSwitchPage(),
  },
);

import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/setup/campus_pick_page.dart';
import 'package:cgpa_calculator/features/setup/owner_setup_page.dart';
import 'package:go_router/go_router.dart';

/// Owner setup and the owner's campus picker.
final setupModule = FeatureModule(
  id: 'setup',
  routes: [
    GoRoute(
      path: 'setup/owner',
      redirect: (_, _) => myRoles.value.owner ? null : Routes.home,
      builder:
          (c, _) => OwnerSetupPage(
            email: myRoles.value.email,
            onDone: () {
              ownerSetupDue.value = false;
              c.go(Routes.home);
            },
          ),
    ),
    GoRoute(
      path: 'campus',
      redirect: (_, _) => myRoles.value.owner ? null : Routes.home,
      builder: (_, _) => const CampusPickPage(),
    ),
  ],
  bare: {Routes.previewCampus: (_, _) => const CampusPickPage()},
);

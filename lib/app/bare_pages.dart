import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/features/more/representatives_page.dart';
import 'package:cgpa_calculator/features/roles/rep_profile.dart';
import 'package:cgpa_calculator/features/roles/role_switch_page.dart';
import 'package:cgpa_calculator/features/setup/campus_pick_page.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';

/// The pages a feature opens by route name ([openRoute]) that another
/// feature owns, so the caller imports none of them. Used only when no router
/// is above (widget tests); the app's own routes are in `router.dart`.
/// Temporary: W4's modules register their own routes.
void registerBarePages() {
  bareNotFound = () => const NotFoundPage();
  for (final m in modules) {
    m.bare.forEach(registerBarePage);
  }
  registerBarePage(
    Routes.representatives,
    (_, _) => const RepresentativesPage(),
  );
  registerBarePage(Routes.welcome, (_, _) => const RepProfilePage());
  registerBarePage(Routes.previewCampus, (_, _) => const CampusPickPage());
  registerBarePage(Routes.roles, (_, _) => const RoleSwitchPage());
  registerBarePage(Routes.openAs, (_, _) => const RoleSwitchPage());
}

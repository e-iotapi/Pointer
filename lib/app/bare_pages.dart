import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module_registry.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/features/more/representatives_page.dart';
import 'package:cgpa_calculator/features/settings/settings_page.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';

/// The pages a feature opens by route name ([openRoute]) that another
/// feature owns, so the caller imports none of them. Used only when no router
/// is above (widget tests); the app's own routes are in `router.dart`.
/// Temporary: W4's modules register their own routes.
void registerBarePages() {
  bareNotFound = () => const NotFoundPage();
  settingsEntriesOf = settingsEntries;
  for (final m in modules) {
    m.bare.forEach(registerBarePage);
  }
  registerBarePage(
    Routes.representatives,
    (_, _) => const RepresentativesPage(),
  );
}

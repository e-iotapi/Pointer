import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/features/settings/settings_page.dart';
import 'package:go_router/go_router.dart';

/// The Settings page.
final settingsModule = FeatureModule(
  id: 'settings',
  routes: [GoRoute(path: 'settings', builder: (_, _) => const SettingsPage())],
);

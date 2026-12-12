import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/features/contribute/contribute_module.dart';
import 'package:cgpa_calculator/features/import/import_module.dart';
import 'package:cgpa_calculator/features/marks/marks_module.dart';
import 'package:cgpa_calculator/features/offshoot/offshoot_module.dart';
import 'package:cgpa_calculator/features/resources/resources_module.dart';
import 'package:cgpa_calculator/features/reviews/reviews_module.dart';
import 'package:cgpa_calculator/features/roles/roles_module.dart';
import 'package:cgpa_calculator/features/settings/settings_module.dart';
import 'package:cgpa_calculator/features/setup/setup_module.dart';
import 'package:cgpa_calculator/features/stats/stats_module.dart';
import 'package:cgpa_calculator/features/tour/tour_module.dart';

/// Every feature module, in the order that reproduces today's More cards
/// and routes. Add a feature: a folder, its `<feature>_module.dart`, one line
/// here.
final List<FeatureModule> modules = [
  statsModule,
  marksModule,
  reviewsModule,
  resourcesModule,
  contributeModule,
  rolesModule,
  setupModule,
  settingsModule,
  importModule,
  offshootModule,
  tourModule,
];

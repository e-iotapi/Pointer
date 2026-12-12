import 'dart:async';
import 'dart:io';

import 'package:cgpa_calculator/app/module_registry.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/search/hints.dart';
import 'package:cgpa_calculator/shared/sheets/contribute_prompt.dart';
import 'package:cgpa_calculator/features/contribute/leaderboard_page.dart';

/// Every test sees the catalogue the app boots from: the shipped asset.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  useCatalog(Catalog.fromJson(File(catalogAsset).readAsStringSync()));
  registerModules();
  sparklesFly = false;
  loadSearchHints = false;
  reviewsPromptOff = true;
  await testMain();
}

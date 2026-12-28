import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:hive_ce/hive.dart';

/// Reads the saved settings into the globals.
void _loadSettings(Box settingsBox) {
  AppSettings.attach(settingsBox);
  loadPinnedCategories(settingsBox);
}

/// Opens the settings and course boxes and loads the saved settings.
Future<void> basicStartup() async {
  var settingsBox = await Hive.openBox('settingsBox');
  await Hive.openBox<Course>('coursesBox');
  _loadSettings(settingsBox);
  await Hive.openBox<Course>('offshootBox');
}

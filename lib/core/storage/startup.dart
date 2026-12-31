import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/perf/perf.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

/// Hive on the device, with the course and marks adapters registered. Runs
/// before any box holding them opens (`Sync.openBoxes`).
Future<void> initHiveStorage() async {
  await Perf.time('startup.hiveInit', Hive.initFlutter);
  Hive.registerAdapter(CourseAdapter());
  registerMarksAdapters();
}

/// The campus saved in settings, or null before setup. Reads the box, so it
/// works before [basicStartup] attaches the settings.
String? readBootCampus() => switch (Hive.box('settingsBox').get('campus')) {
  final String c => c,
  _ => null,
};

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

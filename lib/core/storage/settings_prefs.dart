import 'package:hive_ce/hive.dart';

/// The settings box as the features hold it (a remembered "seen" flag, the
/// reviewed course ids).
typedef PrefsBox = Box;

/// The settings box when it is open, else null.
PrefsBox? settingsBoxIfOpen() =>
    Hive.isBoxOpen('settingsBox') ? Hive.box('settingsBox') : null;

/// Writes the campus name and two-digit batch to the settings box.
Future<void> saveCampusBatchPrefs(String campus, int batch) async {
  final box = await Hive.openBox('settingsBox');
  await box.put('campus', campus);
  await box.put('batch', batch);
}

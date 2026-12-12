import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:hive_ce/hive.dart';

/// The saved settings, typed, over the same `settingsBox` keys as before.
///
/// Setters change the value in memory only (screens edit drafts); the
/// `save*` methods write the keys, exactly as the old `set*` persisters did.
class AppSettings {
  /// The settings in use. Defaults until [attach] loads the box.
  static AppSettings instance = AppSettings();

  /// Loads [box] into a new [instance] and returns it.
  static AppSettings attach(Box box) {
    final s = AppSettings();
    s.discipline = box.get('selecteddiscipline', defaultValue: s.discipline);
    s.batch = box.get('batch', defaultValue: 24);
    s.campus = Campus.named(box.get('campus') as String?);
    loadPinnedCategories(box);
    // Saved names from the removed colour themes fall back to White or Black.
    s.theme = AppPalette.resolveName(
      box.get('selected_theme', defaultValue: s.theme),
    );
    s.degreeSelected = box.get('degree_selected', defaultValue: false);
    s.sort = box.get('currentsort', defaultValue: s.sort);
    s.sem = box.get('currentsem', defaultValue: s.sem);
    s.profile1 = box.get('profile1n', defaultValue: s.profile1);
    s.profile2 = box.get('profile2n', defaultValue: s.profile2);
    for (var i = 0; i < s.moreProfiles.length; i++) {
      s.moreProfiles[i] = box.get(
        'profile${i + 3}n',
        defaultValue: 'Profile ${i + 3}',
      );
    }
    final pair = box.get('comparePair');
    if (pair is List && pair.length == 2) {
      s.comparePair = (pair[0] as int, pair[1] as int);
    }
    return instance = s;
  }

  String discipline = '----';
  int batch = 24;
  Campus? campus;
  String theme = 'White';
  bool degreeSelected = false;
  String sort = 'Sort by Credits(Asc)';
  String sem = '1 - 1';
  String profile1 = 'Actual';
  String profile2 = 'Expected';

  /// The names of profiles 3 to 5.
  final List<String> moreProfiles = ['Profile 3', 'Profile 4', 'Profile 5'];
  (int, int) comparePair = (1, 2);

  Future<Box> get _box => Hive.openBox('settingsBox');

  /// Saves the batch, discipline and campus (and that a degree is chosen).
  Future<void> saveDiscipline() async {
    final box = await _box;
    await box.put('batch', batch);
    await box.put('selecteddiscipline', discipline);
    if (campus != null) await box.put('campus', campus!.name);
    await box.put('degree_selected', true);
  }

  Future<void> saveSort() async => (await _box).put('currentsort', sort);

  Future<void> saveTheme() async => (await _box).put('selected_theme', theme);

  Future<void> saveSem() async => (await _box).put('currentsem', sem);

  /// Saves the profile names and the compared pair.
  Future<void> saveProfiles() async {
    final box = await _box;
    await box.put('profile1n', profile1);
    await box.put('profile2n', profile2);
    for (var i = 0; i < moreProfiles.length; i++) {
      await box.put('profile${i + 3}n', moreProfiles[i]);
    }
    await box.put('comparePair', [comparePair.$1, comparePair.$2]);
  }
}

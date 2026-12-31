import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:hive_ce/hive.dart';

/// The saved settings, typed, over the same `settingsBox` keys as before.
///
/// Setters change the value in memory only (screens edit drafts); the
/// `save*` methods write the keys, exactly as the old `set*` persisters did.
class AppSettings {
  /// The settings in use. Defaults until [attach] loads the box.
  static AppSettings instance = AppSettings();

  /// Loads [box] into a new [instance] and returns it. A value of the wrong
  /// type reads as its default; one of the right type that this version does
  /// not know (a theme from a newer one) stays in the box as it is.
  static AppSettings attach(Box box) {
    final s = AppSettings();
    s.discipline = _as(box, 'selecteddiscipline', s.discipline);
    s.batch = _as<num>(box, 'batch', s.batch).toInt();
    s.campus = Campus.named(_as<String?>(box, 'campus', null));
    // Saved names from the removed colour themes fall back to White or Black.
    s.theme = AppPalette.resolveName(_as(box, 'selected_theme', s.theme));
    s.degreeSelected = _as(box, 'degree_selected', s.degreeSelected);
    s.sort = _as(box, 'currentsort', s.sort);
    s.sem = _as(box, 'currentsem', s.sem);
    s.profile1 = _as(box, 'profile1n', s.profile1);
    s.profile2 = _as(box, 'profile2n', s.profile2);
    for (var i = 0; i < s.moreProfiles.length; i++) {
      s.moreProfiles[i] = _as(box, 'profile${i + 3}n', s.moreProfiles[i]);
    }
    if (box.get('comparePair') case [final num a, final num b]) {
      s.comparePair = (a.toInt(), b.toInt());
    }
    return instance = s;
  }

  static T _as<T>(Box box, String key, T fallback) => switch (box.get(key)) {
    final T v => v,
    _ => fallback,
  };

  /// The keys [attach] reads. The box holds much more (overrides, minors,
  /// stars, exam facts), which is not a setting to reset.
  static const savedKeys = [
    'selecteddiscipline',
    'batch',
    'campus',
    'selected_theme',
    'degree_selected',
    'currentsort',
    'currentsem',
    'profile1n',
    'profile2n',
    'profile3n',
    'profile4n',
    'profile5n',
    'comparePair',
  ];

  /// Forgets every saved setting, so each reads as its default again.
  static Future<void> resetSaved() async =>
      (await Hive.openBox('settingsBox')).deleteAll(savedKeys);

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

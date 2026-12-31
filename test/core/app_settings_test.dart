import 'dart:io';

import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory tmp;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('settings');
    Hive.init(tmp.path);
  });
  tearDown(() async {
    await Hive.close();
    tmp.deleteSync(recursive: true);
  });

  test('an empty box gives the defaults', () async {
    final a = AppSettings.attach(await Hive.openBox('settingsBox'));
    expect(a.discipline, '----');
    expect(a.batch, 24);
    expect(a.campus, isNull);
    expect(a.theme, 'White');
    expect(a.degreeSelected, false);
    expect(a.sort, 'Sort by Credits(Asc)');
    expect(a.sem, '1 - 1');
    expect([a.profile1, a.profile2], ['Actual', 'Expected']);
    expect(a.moreProfiles, ['Profile 3', 'Profile 4', 'Profile 5']);
    expect(a.comparePair, (1, 2));
  });

  test('a box written by the old code reads back the same', () async {
    final box = await Hive.openBox('settingsBox');
    await box.putAll({
      'selecteddiscipline': 'B3A7',
      'batch': 23,
      'campus': 'hyderabad',
      'selected_theme': 'Cyberpunk',
      'degree_selected': true,
      'currentsort': 'Sort by Grades(Des)',
      'currentsem': '2 - 1',
      'profile1n': 'Real',
      'profile4n': 'Mine',
      'comparePair': [2, 4],
    });
    final a = AppSettings.attach(box);
    expect(a.discipline, 'B3A7');
    expect(a.batch, 23);
    expect(a.campus, Campus.named('hyderabad'));
    expect(a.theme, 'Black');
    expect(a.degreeSelected, true);
    expect(a.sort, 'Sort by Grades(Des)');
    expect(a.sem, '2 - 1');
    expect(a.profile1, 'Real');
    expect(a.moreProfiles, ['Profile 3', 'Mine', 'Profile 5']);
    expect(a.comparePair, (2, 4));
  });

  test(
    'a value of the wrong type reads as its default and does not throw',
    () async {
      final box = await Hive.openBox('settingsBox');
      for (final bad in <Object>[
        7,
        1.5,
        true,
        'text',
        [1],
        {'a': 1},
      ]) {
        await box.putAll({for (final k in AppSettings.savedKeys) k: bad});
        final a = AppSettings.attach(box);
        if (bad is! String) {
          expect(
            (a.discipline, a.sem, a.profile1, a.moreProfiles.first),
            ('----', '1 - 1', 'Actual', 'Profile 3'),
            reason: '$bad',
          );
        }
        if (bad is! num) expect(a.batch, 24, reason: '$bad');
        if (bad is! bool) expect(a.degreeSelected, false, reason: '$bad');
        expect(a.campus, isNull, reason: '$bad');
        expect(a.comparePair, (1, 2), reason: '$bad');
        expect(a.theme, 'White', reason: '$bad');
      }
      // A pair of the right shape with a wrong element, and a batch as a double.
      await box.putAll({
        'comparePair': [1, 'x'],
        'batch': 23.0,
      });
      expect(
        (AppSettings.attach(box).comparePair, AppSettings.attach(box).batch),
        ((1, 2), 23),
      );
    },
  );

  test('a value a newer version saved is not lost', () async {
    final box = await Hive.openBox('settingsBox');
    const newer = {
      'selected_theme': 'System',
      'currentsort': 'Sort by Mood',
      'campus': 'mumbai',
      'some_new_key': {'a': 1},
    };
    await box.putAll(newer);
    final a = AppSettings.attach(box);
    expect((a.theme, a.sort, a.campus), ('White', 'Sort by Mood', null));
    await a.saveSem();
    await a.saveProfiles();
    for (final e in newer.entries) {
      expect(box.get(e.key), e.value, reason: e.key);
    }
  });

  test('setters stay in memory; save writes the same keys and types', () async {
    final box = await Hive.openBox('settingsBox');
    AppSettings.attach(box);
    AppSettings.instance.batch = 22;
    AppSettings.instance.sem = '3 - 2';
    AppSettings.instance.comparePair = (1, 3);
    expect(box.get('batch'), isNull);
    await AppSettings.instance.saveDiscipline();
    await AppSettings.instance.saveSem();
    await AppSettings.instance.saveProfiles();
    expect(box.get('batch'), 22);
    expect(box.get('currentsem'), '3 - 2');
    expect(box.get('comparePair'), [1, 3]);
    expect(box.get('degree_selected'), true);
  });
}

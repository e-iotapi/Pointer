import 'dart:io';

import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('devbox');
    Hive.init(dir.path);
  });
  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  test(
    'a fresh device restores scores through onDevice() once the box is open',
    () async {
      await Hive.openBox(deviceBoxName);
      ScreenScore.onDevice().restore(
        {'calendar': 250, 'at': 100},
        ['calendar'],
      );
      expect(Hive.box(deviceBoxName).get('use.calendar'), isNotNull);
      expect(ScreenScore.onDevice().seen, isTrue);
    },
  );

  test(
    'a uid switch clears the previous account deviceBox even if closed',
    () async {
      final b = await Hive.openBox(deviceBoxName);
      await b.put('use.calendar', {'s': 1.0, 't': 1});
      await b.put('usage_seeded', true);
      await Hive.close();
      await clearAccountCaches();
      final after = await Hive.openBox(deviceBoxName);
      expect(after.isEmpty, isTrue);
    },
  );

  test('export clamps to 1..100000 and at >= 0', () {
    final s = ScreenScore(
      load:
          () => {
            'use.marks': {'s': 5000.0, 't': 0},
          },
      save: (_, _) {},
      nowMs: () => 0,
    );
    expect(s.export(['marks']), {'marks': 100000, 'at': 0});
  });
}

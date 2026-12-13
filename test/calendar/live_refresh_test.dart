import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/features/calendar/calendar_page_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Future<void> _head(int tt, {int reviews = 1}) => sharedCacheBox!.put(
  'head|goa',
  jsonEncode({
    'at': 1,
    'v': Head(v: {Paths.timetable: tt, 'reviews': reviews}).toMap(),
    'ver': null,
  }),
);

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cal_live');
    Hive.init(dir.path);
    await openSharedCache();
    await _head(5);
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'a moved timetable marker asks for one load; other markers do not',
    () async {
      final c = CalendarPageController(
        today: DateTime(2026, 12, 12),
        campus: 'goa',
      );
      await c.load();
      expect(c.timetableMoved, isFalse);
      await _head(5, reviews: 2); // another marker moved
      expect(c.timetableMoved, isFalse);
      await _head(6); // the timetable moved
      expect(c.timetableMoved, isTrue);
      await c.load(); // the one reload
      expect(c.timetableMoved, isFalse);
    },
  );
}

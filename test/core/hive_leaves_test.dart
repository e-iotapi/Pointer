import 'dart:io';

import 'package:cgpa_calculator/core/roles/recent_open_as.dart';
import 'package:cgpa_calculator/core/storage/settings_prefs.dart';
import 'package:cgpa_calculator/core/timetable/calendar_box.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('hive_leaves');
    Hive.init(dir.path);
  });
  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  test('closed boxes read as empty', () {
    expect(openedRecently(), isEmpty);
    expect(settingsBoxIfOpen(), isNull);
    expect(peekCalendarStore(0), isNull);
  });

  test('open-as recents round-trip, newest first, eight at most', () async {
    await Hive.openBox('deviceBox');
    for (var i = 0; i < 10; i++) {
      await rememberOpenAs('k$i');
    }
    await rememberOpenAs('k5');
    expect(openedRecently().length, 8);
    expect(openedRecently().first, 'k5');
  });

  test('campus and batch land under the same keys', () async {
    await saveCampusBatchPrefs('goa', 24);
    final b = settingsBoxIfOpen()!;
    expect(b.get('campus'), 'goa');
    expect(b.get('batch'), 24);
  });
}

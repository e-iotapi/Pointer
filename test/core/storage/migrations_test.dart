import 'dart:io';

import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/migrations.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/script.dart' show addOrUpdateCourse;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Course _c(String id, {int grade = 8, String sem = '2 - 1'}) => Course(
  title: 'T $id',
  id: id,
  credits: 4,
  grade1: grade,
  grade2: -2,
  discipline: 'A7',
  sem: sem,
  elective: 'CDC',
  more: {3: 7},
);

void main() {
  late Directory dir;
  late Box<Course> box;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_mig');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    box = await Hive.openBox<Course>(coursesBoxName);
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'addOrUpdateCourse on an int-keyed course does not duplicate it',
    () async {
      final k = await box.add(_c('CS F111'));
      await addOrUpdateCourse(_c('CS F111', grade: 10));
      expect(box.length, 1);
      expect(box.get(k)!.grade1, 10);
    },
  );

  test(
    'M1 merges identical copies, keeps the first key, is idempotent',
    () async {
      final k = await box.add(_c('CS F111'));
      await box.put('CS F111', _c('CS F111'));
      await box.put('CS F211', _c('CS F211'));
      expect(await runMigrations(), 1);
      expect(box.keys.toList(), [k, 'CS F211']);
      expect(await runMigrations(), 0);
    },
  );

  test('M1 leaves differing copies, and other semesters, alone', () async {
    await box.add(_c('CS F111'));
    await box.put('CS F111', _c('CS F111', grade: 9));
    await box.put('BITS F412#2', _c('BITS F412', sem: '5 - 2'));
    await box.put('BITS F412', _c('BITS F412', sem: '5 - 1'));
    expect(await runMigrations(), 0);
    expect(box.length, 4);
  });

  test(
    'M2 resets a stored dubai campus, is idempotent, ignores others',
    () async {
      final settings = await Hive.openBox('settingsBox');
      final device = await Hive.openBox('deviceBox');
      await settings.put('campus', 'dubai');
      await device.put('previewCampus', 'dubai');
      expect(resetRemovedCampus('f20230802@hyderabad.bits-pilani.ac.in'), 1);
      expect(settings.get('campus'), 'hyderabad');
      expect(device.get('previewCampus'), 'hyderabad');
      expect(resetRemovedCampus('f20230802@hyderabad.bits-pilani.ac.in'), 0);
      await settings.put('campus', 'dubai');
      await device.put('previewCampus', 'dubai');
      expect(resetRemovedCampus('owner@example.com'), 1);
      expect(settings.get('campus'), 'goa');
      expect(device.get('previewCampus'), 'goa');
      await settings.put('campus', 'pilani');
      expect(resetRemovedCampus('owner@example.com'), 0);
      expect(settings.get('campus'), 'pilani');
    },
  );
}

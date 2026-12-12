import 'dart:io';

import 'package:cgpa_calculator/core/grading/semester_figures.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Course _c(String id, String sem, double cr, int g) => Course(
  title: id,
  id: id,
  credits: cr,
  grade1: g,
  grade2: -2,
  discipline: 'B3',
  sem: sem,
  elective: 'CDC',
);

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('figures');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    final box = await Hive.openBox<Course>(coursesBoxName);
    await box.putAll({
      'A': _c('A', '1 - 1', 4.0, 10),
      'B': _c('B', '1 - 1', 2.0, 8),
      'C': _c('C', '1 - 2', 3.0, 6),
    });
    AppSettings.instance =
        AppSettings()
          ..discipline = 'B3A7'
          ..sem = '1 - 1';
    selectedprofile = 1;
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  test('sgcalc and cgcalc keep their figures', () {
    expect(sgcalc('1 - 1'), 9.33);
    expect(sgcalc('1 - 2'), 6.0);
    expect(cgcalc(), 8.22);
  });

  test('a profile that does not exist gives -3', () {
    selectedprofile = 9;
    expect(sgcalc('1 - 1'), -3.0);
    expect(cgcalc(), -3.0);
    selectedprofile = 1;
  });

  test('creditTotals fills the credit globals', () {
    creditTotals();
    expect(scred1, 6);
    expect(ccred1, 9);
  });
}

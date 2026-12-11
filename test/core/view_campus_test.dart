import 'dart:io';

import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  test('closed box: nothing stored, setter saves nothing', () async {
    roleStore = null;
    expect(viewCampus(), isNull);
    await setViewCampus('goa');
    expect(viewCampus(), isNull);
  });

  test('the setter writes the previewCampus key', () async {
    final dir = await Directory.systemTemp.createTemp('hive_view_campus');
    Hive.init(dir.path);
    await Hive.openBox(deviceBoxName);
    await setViewCampus('hyderabad');
    expect(Hive.box(deviceBoxName).get('previewCampus'), 'hyderabad');
    await Hive.close();
  });
}

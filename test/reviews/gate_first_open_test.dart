// First open with the gate on and never loaded: the Reviews home waits for the
// gate (no search, no stats reads), then shows Locked.
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Course _c(String id, String tag) => Course(
  title: 'Title $id',
  id: id,
  credits: 3,
  grade1: 9,
  grade2: -2,
  discipline: 'A7',
  sem: '2 - 1',
  elective: tag,
);

void main() {
  setUpAll(() async {
    Hive.init((await Directory.systemTemp.createTemp('gate_rec')).path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    await Hive.openBox<Course>(coursesBoxName);
    await openSharedCache();
    await Hive.openBox('settingsBox');
  });
  tearDown(() => roleStore = null);

  testWidgets('first open with the gate on waits, then locks: no flash', (
    t,
  ) async {
    final db = FakeFirebaseFirestore();
    roleStore = RoleStore(
      db,
      me: 'f20230456@goa.bits-pilani.ac.in',
      myName: 'Student',
    );
    myUid = 'u-me';
    AppSettings.instance.sem = '2 - 2';
    AppSettings.instance.discipline = '----';
    await t.runAsync(() async {
      await Hive.box<Course>(coursesBoxName).addAll([
        _c('HSS F101', Elective.humanity.tag),
        _c('BITS F201', Elective.open.tag),
      ]);
      await db.collection('reviewGate').doc('goa').set({'on': true});
    });
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: const ReviewsHome(),
      ),
    );
    // The first frame: header, tabs and a spinner; no search or course rows.
    expect(find.text('Courses'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Course or professor'), findsNothing);
    for (var i = 0; i < 3; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await t.pump();
    }
    expect(find.text('Course or professor'), findsNothing);
    expect(find.text('Review my electives'), findsOneWidget);
  });
}

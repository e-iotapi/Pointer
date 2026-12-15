// GateReady runs recoverMyReviews: a student who reviewed on another device and
// deep-links to a gated page is not shown Locked.
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/reviews/gate.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/core/reviews/gate_store.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/reviews/gate_ready.dart';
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

  testWidgets('GateReady recovers reviews made elsewhere before it draws', (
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
      await GateStore(roleStore!).of('goa');
    });
    await t.runAsync(() async {
      for (final c in ['HSS F101', 'BITS F201']) {
        await reviewStore!.save(
          courseId: c,
          campus: 'goa',
          term: '2024-25-1',
          professorId: null,
          stars: 4,
          recommend: true,
          grade: 'ND',
        );
      }
      // This device's own list is gone; the saved reads stay.
      await Hive.box('settingsBox').delete('myReviews');
    });
    expect(myGate('goa'), GateState.locked);
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: GateReady(
          campus: 'goa',
          header: const SizedBox(),
          builder: (_) => const Text('page'),
        ),
      ),
    );
    for (var i = 0; i < 2; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await t.pump();
    }
    expect(myGate('goa'), GateState.unlocked);
    expect(find.text('page'), findsOneWidget);
  });
}

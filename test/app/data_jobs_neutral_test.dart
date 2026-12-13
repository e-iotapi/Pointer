import 'dart:io';

import 'package:cgpa_calculator/app/prefetch_levels.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Grant _g(GrantRole role, String scope, {String campus = 'goa'}) => Grant(
  role: role,
  email: 'f20230802@goa.bits-pilani.ac.in',
  name: 'P',
  campus: campus,
  scope: scope,
  active: true,
  expiresAt: DateTime.now().add(const Duration(days: 100)),
);

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_dj');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
    await openSharedCache();
  });
  tearDown(() async {
    roleStore = null;
    myRoles.value = MyRoles.none;
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  const email = 'f20230802@goa.bits-pilani.ac.in';
  // Job counts per level of the hand-written prefetchLevels() before C2.
  final fixtures = <String, (MyRoles, List<int>)>{
    'student': (MyRoles.none, [8, 0, 1]),
    'cr': (
      MyRoles(email: email, grants: [_g(GrantRole.course, 'CS F111')]),
      [8, 0, 2],
    ),
    'president': (
      MyRoles(email: email, grants: [_g(GrantRole.dept, 'CS')]),
      [8, 0, 3],
    ),
    'owner': (const MyRoles(email: email, owner: true), [8, 0, 7]),
  };

  for (final e in fixtures.entries) {
    test('job set for ${e.key} equals the old levels', () {
      startRoles(FakeFirebaseFirestore(), email: email, name: 'S');
      myRoles.value = e.value.$1;
      final levels = prefetchLevels();
      expect([for (final l in levels) l.length], e.value.$2);
      final jobs = dataJobs();
      final ids = [for (final j in jobs) j.id];
      expect(ids.toSet().length, ids.length, reason: 'ids are unique');
      expect([
        for (final t in [2, 3, 4]) jobs.where((j) => j.tier == t).length,
      ], e.value.$2);
      expect(ids.where((i) => i.startsWith('admin:')).first, 'admin:president');
    });
  }
}

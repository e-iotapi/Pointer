// Load on open: a Reviews screen reads when it opens; a reopen with nothing
// moved reads 0; a moved per-course marker re-reads that course only.
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/heads/heads.dart' show headFor;
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/core/reviews/review_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews_controller.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  const me = 'f20230456@goa.bits-pilani.ac.in';
  const x = 'CS F211', x2 = 'CS F212', y2 = 'CS F213';

  late FakeFirebaseFirestore db;

  Future<void> marker(String path, int n) => db.doc('heads/goa').set({
    'v': {path: n},
  }, SetOptions(merge: true));

  Future<void> forgetHead() => sharedCacheBox!.delete('head|goa');

  Future<void> seed(String c) async {
    await db.collection('professors').doc('pr-a').set({
      'name': 'Asha Rao',
      'campus': 'goa',
      'department': 'CS',
      'aliases': <String>[],
      'mergedIds': <String>[],
      'active': true,
      'nameTokens': ['asha', 'rao'],
    });
    await ReviewStore(db, uid: 'u1', roles: roleStore).save(
      courseId: c,
      campus: 'goa',
      term: '2024-25-1',
      professorId: 'pr-a',
      stars: 4,
      recommend: true,
      grade: 'A',
      marks: 70,
      text: 'saved review $c',
    );
    await marker('reviews/$c', 1);
  }

  /// What opening the course page shows: reviews listed, course count,
  /// professor-counter total. A read that happened shows in these numbers
  /// (Perf only counts in a POINTER_PERF build).
  Future<(int, int, int)> open(String c) async {
    final ctrl = CourseReviewsController(c);
    final m = await ctrl.load();
    return (
      ctrl.reviews.length,
      m.course.count,
      m.taughtBy.fold(0, (n, e) => n + e.$2.count),
    );
  }

  /// Writes through the store forget this device's saved copies, as they
  /// should; put them back, so only the marker decides what is read again.
  Future<void> keepSaved(Future<void> Function() write) async {
    final box = sharedCacheBox!;
    final saved = {for (final k in box.keys) k: box.get(k)};
    await write();
    await box.putAll(saved);
  }

  /// A second student reviews [c] (counters, mirror and marker move by one).
  Future<void> otherReviews(String c) =>
      ReviewStore(db, uid: 'u2', roles: roleStore).save(
        courseId: c,
        campus: 'goa',
        term: '2024-25-1',
        professorId: 'pr-a',
        stars: 3,
        recommend: true,
        grade: 'B',
        marks: 60,
        text: 'second review $c',
      );

  setUp(() {
    db = FakeFirebaseFirestore();
    roleStore = RoleStore(db, me: me, myName: 'Student');
    myUid = 'u-me';
    addTearDown(() {
      roleStore = null;
      myUid = null;
    });
  });

  Future<void> storage() async {
    Hive.init((await Directory.systemTemp.createTemp('lo_reads')).path);
    await openSharedCache();
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    await Hive.openBox<Course>(coursesBoxName);
  }

  testWidgets('a reopen with nothing moved reads nothing; a moved course marker '
      're-reads that course only', (t) async {
    // Real-time work first: once a widget is pumped, Hive writes stall.
    await t.runAsync(() async {
      await storage();
      await seed(x2);
      await seed(y2);
      await refreshGate('goa');
      await open(x2);
      await open(y2);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final campus = (await db.doc('heads/goa').get()).data()!['v']['reviews'];
      await keepSaved(() async {
        await otherReviews(x2);
        await otherReviews(y2);
      });
      // Put every marker back: the data moved, the versions did not.
      await marker('reviews', campus as int);
      await marker('reviews/$x2', 1);
      await marker('reviews/$y2', 1);
      await forgetHead();
      expect(await open(x2), (1, 1, 1), reason: 'unmoved: saved copy');
      expect(await open(y2), (1, 1, 1), reason: 'unmoved: saved copy');
      // Only X's marker moves.
      await marker('reviews/$x2', 3);
      await forgetHead();
      expect(await open(y2), (1, 1, 1), reason: 'Y did not move');
      // The course total comes from the campus index, whose marker did not move.
      expect(await open(x2), (2, 1, 2), reason: 'X moved: read again');
    });

    // A reopen with nothing moved reads nothing.
    await t.runAsync(() async {
      await seed(x);
      await forgetHead(); // a head that has x's marker
      await refreshGate('goa');
      expect(await open(x), (1, 1, 1)); // first open reads
      await Future<void>.delayed(const Duration(milliseconds: 100));
      // The data changes behind the marker (a console edit): a reopen with
      // the marker unmoved must not read it.
      await keepSaved(() => otherReviews(x));
      await marker('reviews/$x', 1);
      await forgetHead();
      // Saved now: the widget's own head read would write under fake time.
      await headFor('goa', db: db);
    });
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: const CourseReviewsPage(courseId: x),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('saved review $x'), findsOneWidget);
    expect(find.text('second review $x'), findsNothing, reason: 'no read');
  });
}

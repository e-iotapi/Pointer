// U10: the compulsory-reviews gate on the student's screens and the staff row.
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'dart:io';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/reviews/gate.dart';
import 'package:cgpa_calculator/core/reviews/gate_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/features/reviews/compulsory_pick.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/core/heads/heads.dart' show headFor;
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/features/reviews/review_form.dart';
import 'package:cgpa_calculator/shared/widgets/stars.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _me = 'f20230456@goa.bits-pilani.ac.in';

class _Offerings implements OfferingSource {
  @override
  Future<Offering?> get(String courseId, String campus, String term) async =>
      Offering(
        courseId: courseId,
        campus: campus,
        term: term,
        components: const [],
        updatedAt: 0,
      );
}

Course _c(String id, String tag, {String sem = '2 - 1'}) => Course(
  title: 'Title $id',
  id: id,
  credits: 3,
  grade1: 9,
  grade2: -2,
  discipline: 'A7',
  sem: sem,
  elective: tag,
);

void main() {
  late FakeFirebaseFirestore db;

  setUpAll(() async {
    Hive.init((await Directory.systemTemp.createTemp('gate_ui')).path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    await Hive.openBox<Course>(coursesBoxName);
    await openSharedCache();
    await Hive.openBox('settingsBox');
  });

  setUp(() async {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    db = FakeFirebaseFirestore();
    roleStore = RoleStore(db, me: _me, myName: 'Student');
    myUid = 'u-me';
    offeringSource = _Offerings();
    AppSettings.instance.sem = '2 - 2';
    AppSettings.instance.discipline = '----';
    await Hive.box<Course>(coursesBoxName).clear();
    await sharedCacheBox!.clear();
    await Hive.box('settingsBox').clear();
  });

  tearDown(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    roleStore = null;
    myUid = null;
    offeringSource = null;
  });

  Widget app(Widget home) =>
      MaterialApp(theme: AppPalette.light.materialTheme, home: home);

  /// Lets writes started under fake time finish on real time; a stuck one
  /// would block the box for every later test.
  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await t.pump();
  }

  /// Three electives taken, and the gate on and saved for goa.
  Future<void> locked(WidgetTester t, {bool on = true}) => t.runAsync(() async {
    await Hive.box<Course>(coursesBoxName).addAll([
      _c('HSS F101', Elective.humanity.tag),
      _c('BITS F201', Elective.open.tag),
      _c('CS F211', Elective.cdc1.tag), // a CDC never counts
    ]);
    await db.collection('reviewGate').doc('goa').set({'on': on});
    await GateStore(roleStore!).of('goa');
    await headFor('goa', db: db); // saved: a page's own head read would stick
    // Reviews home reads each elective's own review while locked
    // (recoverMyReviews): saved here, or its cache write would stick.
    for (final c in ['HSS F101', 'BITS F201']) {
      await reviewStore!.mine(c);
    }
    // Who each can name, saved here: a read from the page under fake time
    // would leave its cache write stuck.
    for (final c in ['HSS F101', 'BITS F201', 'EEE F111', 'HSS F301']) {
      await reviewProfessors(c, 'goa', '2024-25-1');
    }
  });

  testWidgets('locked: no search, no rows, the way out', (t) async {
    await locked(t);
    await t.pumpWidget(app(const ReviewsHome()));
    await t.pump();
    expect(find.text('Review my electives'), findsOneWidget);
    expect(find.text('Course or professor'), findsNothing);
    expect(find.textContaining('Reviews are locked'), findsOneWidget);
    // No count anywhere on the banner.
    expect(find.textContaining('3'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await settle(t);
  });

  testWidgets('locked course page hides reviews, keeps resources', (t) async {
    await locked(t);
    await t.pumpWidget(app(const CourseReviewsPage(courseId: 'HSS F101')));
    await t.pump();
    expect(find.text('Review my electives'), findsOneWidget);
    expect(find.byTooltip('Course resources'), findsOneWidget);
    expect(find.text('Search reviews'), findsNothing);
    await settle(t);
  });

  testWidgets('gate never loaded, first year, or off: not locked', (t) async {
    // Never loaded: unlocked.
    await t.runAsync(
      () => Hive.box<Course>(coursesBoxName).add(_c('HSS F101', 'Humanity')),
    );
    expect(myGate('goa'), isNot(GateState.locked));
    // On, but first year; and on with the gate off.
    await locked(t);
    expect(myGate('goa'), GateState.locked);
    AppSettings.instance.sem = '1 - 2';
    expect(myGate('goa'), GateState.exempt);
  });

  testWidgets('a tick with no stars keeps Post off; search adds a course', (
    t,
  ) async {
    await locked(t);
    await t.runAsync(
      () => Hive.box<Course>(coursesBoxName).add(_c('EEE F111', 'CDC')),
    );
    await t.pumpWidget(app(const CompulsoryPickPage()));
    await t.pumpAndSettle();
    final post = find.widgetWithText(PrimaryButton, 'Review 2 selected');
    expect(t.widget<PrimaryButton>(post).onPressed, isNull);
    await t.tap(find.text('Not listed? Search for an elective'));
    await t.pump();
    await t.enterText(
      find.descendant(
        of: find.byType(SearchBox),
        matching: find.byType(TextField),
      ),
      'EEE F111',
    );
    await t.pump();
    await t.tap(find.text('EEE F111 · Title EEE F111'));
    await t.pump();
    expect(find.text('Review 3 selected'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

  testWidgets('a graded elective whose term is ahead is still listed', (
    t,
  ) async {
    await locked(t);
    await t.runAsync(
      () => Hive.box<Course>(
        coursesBoxName,
      ).add(_c('HSS F301', Elective.humanity.tag, sem: '4 - 2')),
    );
    await t.pumpWidget(app(const CompulsoryPickPage()));
    await t.pumpAndSettle();
    expect(find.textContaining('HSS F301'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

  testWidgets(
    'reviews this device forgot still unlock, read back by recoverMyReviews',
    (t) async {
      await locked(t);
      await t.runAsync(() async {
        // Both electives reviewed (e.g. on another device), but this device's
        // list of them is gone (a sync replaced it) and nothing is cached.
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
        await Hive.box('settingsBox').delete('myReviews');
        await sharedCacheBox!.deleteAll(
          sharedCacheBox!.keys.where((k) => '$k'.startsWith('rmine|')).toList(),
        );
        expect(myGate('goa'), GateState.locked);
        await recoverMyReviews('goa');
      });
      expect(myGate('goa'), GateState.unlocked);
      expect(myReviewedCourses().toSet(), {'HSS F101', 'BITS F201'});
    },
  );

  // Last: its saves leave the shared cache busy for any test after it.
  testWidgets('CompulsoryPick posts the ticked electives and unlocks', (
    t,
  ) async {
    await locked(t);
    await t.pumpWidget(
      app(
        Builder(
          builder:
              (c) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => Navigator.of(c).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const CompulsoryPickPage(),
                        ),
                      ),
                  child: const Text('open'),
                ),
              ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // Both electives share a semester, so both start ticked; no CDC.
    expect(find.text('HSS F101 · Title HSS F101'), findsOneWidget);
    expect(find.text('CS F211 · Title CS F211'), findsNothing);
    expect(find.text('Review 2 selected'), findsOneWidget);
    for (final i in [0, 1]) {
      await t.tap(
        find
            .descendant(
              of: find.byType(Stars).at(i),
              matching: find.byType(Icon),
            )
            .at(3),
      );
      await t.tap(find.text('Yes').at(i));
    }
    await t.pump();
    await t.tap(find.text('Review 2 selected'));
    // Saves finish on real time (Hive deletes under the cache).
    for (
      var i = 0;
      i < 10 && find.text('Reviews unlocked').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await t.pump();
    }
    expect(find.text('Reviews unlocked'), findsOneWidget);
    await t.tap(find.text('See course reviews'));
    await t.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    final mine = await t.runAsync(
      () => Future.wait([
        reviewStore!.mine('HSS F101'),
        reviewStore!.mine('BITS F201'),
      ]),
    );
    expect(mine!.every((r) => r != null && r.stars == 4), isTrue);
  });
}

// Controls is driven by capabilities alone: whoever holds a row behind a
// tile opens Controls and sees that tile, whatever role grants it.
import 'dart:io';

import 'package:cgpa_calculator/admin/admin_home.dart';
import 'package:cgpa_calculator/admin/claim_course_page.dart';
import 'package:cgpa_calculator/admin/course_tools.dart';
import 'package:cgpa_calculator/admin/maintain.dart';
import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

const _me = 'f20240001@goa.bits-pilani.ac.in';
const _gen = 'BITS F225'; // a GEN core course of ELEC's programme AA

Grant _grant(GrantRole role, String scope, {String? programme}) => Grant(
  role: role,
  email: _me,
  name: 'Me',
  campus: 'goa',
  scope: scope,
  programme: programme,
  active: true,
  expiresAt: DateTime.now().add(const Duration(days: 100)),
);

/// The default defs with [role]'s rows changed.
RoleDefs _defs(
  String role, {
  Set<Capability> add = const {},
  Set<Capability> drop = const {},
}) {
  final d = RoleDefs.defaults();
  final v = d[role]!;
  return RoleDefs({
    ...d.byId,
    role: RoleDef(
      id: role,
      name: v.name,
      tag: v.tag,
      caps: {...v.caps, ...add}..removeAll(drop),
      termDays: v.termDays,
      builtin: true,
      fixedReach: v.fixedReach,
    ),
  });
}

/// Where [path] lands under the real admin redirects.
Future<String> _land(WidgetTester t, String path) async {
  GoRoute stub(GoRoute r, {String? as}) => GoRoute(
    path: as ?? r.path,
    redirect: r.redirect,
    builder: (_, _) => const SizedBox(),
    routes: [for (final c in r.routes.whereType<GoRoute>()) stub(c)],
  );
  final router = GoRouter(
    initialLocation: path,
    errorBuilder: (_, _) => const SizedBox(),
    routes: [
      stub(
        (appRoutes.first as GoRoute).routes.whereType<GoRoute>().firstWhere(
          (r) => r.path == 'admin',
        ),
        as: '/admin',
      ),
      GoRoute(path: '/', builder: (_, _) => const SizedBox()),
    ],
  );
  await t.pumpWidget(MaterialApp.router(routerConfig: router));
  await t.pumpAndSettle();
  return router.routerDelegate.currentConfiguration.uri.path;
}

void main() {
  late Directory dir;
  late FakeFirebaseFirestore db;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('hive_unified_controls');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    await Hive.openBox<Course>(coursesBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    db = FakeFirebaseFirestore();
  });

  tearDown(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    roleStore = null;
    myRoles.value = MyRoles.none;
  });

  Future<void> show(WidgetTester t, MyRoles roles, Widget page) async {
    roleStore = RoleStore(db, me: _me, myName: 'Me');
    myRoles.value = roles;
    await t.pumpWidget(
      MaterialApp(theme: AppPalette.light.materialTheme, home: page),
    );
    await t.pumpAndSettle();
  }

  final pres = _grant(GrantRole.dept, 'ELEC', programme: 'AA');
  final cr = _grant(GrantRole.course, 'EEE F311');

  testWidgets(
    'a president reaches Controls and sees every tile their rows open',
    (t) async {
      final roles = MyRoles(email: _me, grants: [pres]);
      expect(roles.reachesAdmin, isTrue);
      await show(t, roles, const AdminHome());
      for (final s in [
        'Contributors',
        'Course tools',
        'Reviews',
        'Appoint someone',
        'Roster',
        'Audit log',
        'Hand over to your successor',
      ]) {
        expect(find.text(s), findsWidgets, reason: s);
      }
      expect(find.text('Timetable'), findsNothing);
    },
  );

  // publishTimetable is an everywhere row: the rules (and reach()) never give
  // it to a president or CR, whatever the defs tick.
  testWidgets('a ticked everywhere row still gives a president nothing', (
    t,
  ) async {
    final roles = MyRoles(
      email: _me,
      grants: [pres],
      defs: _defs('president', add: {Capability.publishTimetable}),
    );
    await show(t, roles, const AdminHome());
    expect(find.text('Timetable'), findsNothing);
    myRoles.value = roles;
    expect(await _land(t, '/admin/timetable'), isNot('/admin/timetable'));
  });

  testWidgets('granting a CR reviewGateSwitch adds Reviews and its route', (
    t,
  ) async {
    final plain = MyRoles(email: _me, grants: [cr]);
    await show(t, plain, const AdminHome());
    expect(find.text('Reviews'), findsNothing);
    expect(await _land(t, '/admin/reviews'), isNot('/admin/reviews'));
    final granted = MyRoles(
      email: _me,
      grants: [cr],
      defs: _defs('cr', add: {Capability.reviewGateSwitch}),
    );
    await show(t, granted, const AdminHome());
    expect(find.text('Reviews'), findsOneWidget);
    expect(await _land(t, '/admin/reviews'), '/admin/reviews');
  });

  testWidgets('revoking approveContributors hides Contributors and its route', (
    t,
  ) async {
    final roles = MyRoles(
      email: _me,
      grants: [pres],
      defs: _defs('president', drop: {Capability.approveContributors}),
    );
    await show(t, roles, const AdminHome());
    expect(find.text('Contributors'), findsNothing);
    myRoles.value = roles;
    expect(await _land(t, '/admin/contributors'), isNot('/admin/contributors'));
  });

  testWidgets('Course tools shows only held rows, Claim a course included', (
    t,
  ) async {
    await show(t, MyRoles(email: _me, grants: [pres]), const CourseToolsPage());
    expect(find.text('By department'), findsOneWidget);
    expect(find.text('Claim a course'), findsOneWidget);

    // A CR holds course rows only.
    await show(t, MyRoles(email: _me, grants: [cr]), const CourseToolsPage());
    expect(find.text('By course'), findsOneWidget);
    for (final s in ['By department', 'Claim a course', 'Bulk upload']) {
      expect(find.text(s), findsNothing, reason: s);
    }

    await show(
      t,
      MyRoles(
        email: _me,
        grants: [pres],
        defs: _defs('president', drop: {Capability.claimElectives}),
      ),
      const CourseToolsPage(),
    );
    expect(find.text('Claim a course'), findsNothing);
  });

  testWidgets(
    'Claim a course searches by code and title, claims and unclaims',
    (t) async {
      await show(
        t,
        MyRoles(email: _me, grants: [pres]),
        const ClaimCoursePage(campus: 'goa'),
      );
      expect(find.byType(SearchBox), findsOneWidget);
      Future<void> search(String q) async {
        await t.enterText(find.byType(TextField).first, q);
        await t.pumpAndSettle();
      }

      await search(_gen);
      expect(find.textContaining('$_gen ·'), findsOneWidget);
      final title = catalog.master.firstWhere((m) => m.id == _gen).title;
      await search(title);
      expect(find.textContaining('$_gen ·'), findsWidgets);
      await search('zzzz no such course');
      expect(find.textContaining('$_gen ·'), findsNothing);

      Future<void> press(String label, String confirm) async {
        final pill = find.widgetWithText(PillButton, label).first;
        await t.ensureVisible(pill);
        await t.tap(pill);
        await t.pumpAndSettle();
        await t.tap(
          find.descendant(
            of: find.byType(IconDialog),
            matching: find.text(confirm),
          ),
        );
        await t.pumpAndSettle();
      }

      await search(_gen);
      await press('Claim', 'Claim course');
      final claims = await db.collection('courseClaims').get();
      expect(claims.docs.single.data()['dept'], 'ELEC');
      expect(find.widgetWithText(PillButton, 'Unclaim'), findsOneWidget);

      await press('Unclaim', 'Unclaim');
      expect((await db.collection('courseClaims').get()).size, 0);
    },
  );

  testWidgets('DeptCourses has no inline Claim button', (t) async {
    await show(
      t,
      MyRoles(email: _me, grants: [pres]),
      const DeptCourses(campus: 'goa', dept: 'ELEC'),
    );
    await t.enterText(find.byType(TextField).first, _gen);
    await t.pumpAndSettle();
    expect(find.widgetWithText(PillButton, 'Claim'), findsNothing);
  });
}

// Every Capability opens one door. A custom role holding just that row sees
// that Controls tile and no other, held directly or previewed by an owner
// through Open as; the inner tools screens follow the same lens.
import 'dart:io';

import 'package:cgpa_calculator/admin/admin_home_parts.dart';
import 'package:cgpa_calculator/admin/claim_course_page.dart';
import 'package:cgpa_calculator/admin/course_tools.dart';
import 'package:cgpa_calculator/admin/maintain.dart';
import 'package:cgpa_calculator/admin/reviews_tools.dart';
import 'package:cgpa_calculator/admin/timetable_admin.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

const _owner = 'owner@example.com';

String _student(String campus) => 'f20240001@$campus.bits-pilani.ac.in';

RoleDef _role(
  Set<Capability> caps,
  String campus,
  String dept, {
  List<String>? noticeDepts,
}) => RoleDef(
  id: 'custom-x',
  name: 'Custom',
  tag: 'CUSTOM',
  caps: caps,
  termDays: 100,
  builtin: false,
  campus: campus,
  dept: dept,
  // Post notices needs an owner-set reach to reach anywhere.
  noticeDepts:
      noticeDepts ??
      (caps.contains(Capability.postNotices) ? const ['all'] : const []),
);

/// A student holding [role] directly.
MyRoles _holder(RoleDef role, {String home = 'goa'}) => MyRoles(
  email: _student(home),
  defs: RoleDefs({...RoleDefs.defaults().byId, role.id: role}),
  custom: Grant(
    role: GrantRole.custom,
    email: _student(home),
    name: 'Me',
    campus: role.campus ?? home,
    scope: 'role',
    active: true,
    expiresAt: DateTime.now().add(const Duration(days: 100)),
    roleId: role.id,
  ),
);

/// The Controls tile titles each door shows.
const _tiles = {
  CapabilityDoor.maintainers: ['Maintainers', 'Appoint someone'],
  CapabilityDoor.rosterAndAudit: ['Roster', 'Audit log'],
  CapabilityDoor.courseTools: ['Course tools'],
  CapabilityDoor.reviews: ['Reviews'],
  CapabilityDoor.contributors: ['Contributors'],
  CapabilityDoor.timetable: ['Timetable'],
  CapabilityDoor.roles: ['Roles'],
  CapabilityDoor.publicContact: ['Public contact'],
  CapabilityDoor.owners: ['Owners'],
  CapabilityDoor.publishAndAnalytics: ['Publish catalogue', 'Site analytics'],
  CapabilityDoor.openAs: ['Open Pointer as'],
  CapabilityDoor.notices: ['Notices'],
};

void main() {
  late Directory dir;
  late FakeFirebaseFirestore db;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('hive_custom_role_ui_map');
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
    viewAs.value = null;
    myRoles.value = MyRoles.none;
  });

  /// Signs in as [role]'s holder, or as the owner previewing it.
  void as(RoleDef role, {required bool lens, String home = 'goa'}) {
    final me = lens ? _owner : _student(home);
    roleStore = RoleStore(db, me: me, myName: 'Me');
    myRoles.value =
        lens
            ? const MyRoles(email: _owner, owner: true)
            : _holder(role, home: home);
    viewAs.value = lens ? ViewAs(role) : null;
  }

  Future<void> show(WidgetTester t, Widget page) async {
    await t.pumpWidget(
      MaterialApp(theme: AppPalette.light.materialTheme, home: page),
    );
    await t.pumpAndSettle();
  }

  group('door map', () {
    test('every capability names a door; Controls rows are its tiles', () {
      expect(Capability.values, hasLength(27));
      for (final c in Capability.values) {
        expect(controlsCaps.contains(c), c.door.inControls, reason: c.name);
        expect(
          appointCaps.contains(c),
          c.door == CapabilityDoor.maintainers,
          reason: c.name,
        );
        expect(
          courseToolsCaps.contains(c),
          c.door == CapabilityDoor.courseTools,
          reason: c.name,
        );
        expect(
          reviewsCaps.contains(c),
          c.door == CapabilityDoor.reviews,
          reason: c.name,
        );
      }
      expect(Capability.contribute.door, CapabilityDoor.contribute);
      expect(Capability.publishDirectly.door, CapabilityDoor.contribute);
      expect(Capability.postNotices.door, CapabilityDoor.notices);
      // Every row now opens a real screen.
      expect(
        Capability.values.where((c) => c.door == CapabilityDoor.unbuilt),
        isEmpty,
      );
      // Inner tool rows all sit behind the Course tools tile.
      for (final c in [...courseToolsDeptCaps, ...courseToolsCourseCaps]) {
        expect(c.door, CapabilityDoor.courseTools, reason: c.name);
      }
    });

    test('a custom role never reaches across campuses (reach == may)', () {
      final me = _holder(
        _role({Capability.courseStructures}, 'goa', 'all'),
        home: 'hyderabad',
      );
      expect(me.reach(Capability.courseStructures), isEmpty);
      expect(me.may(Capability.courseStructures), isFalse);
      final whole = _holder(_role({Capability.courseStructures}, 'goa', 'all'));
      expect(whole.reach(Capability.courseStructures).single.dept, isNull);
    });
  });

  group('onDeptHome (PR #273 audit)', () {
    for (final c in [
      Capability.courseStructures,
      Capability.mergeProfessors,
      Capability.readAuditAndRoster,
    ]) {
      test('a one-row ${c.name} CS role may open DeptHome', () {
        expect(c.onDeptHome, isTrue);
        final me = _holder(_role({c}, 'goa', 'CS'));
        // The `/maintain/:campus/:dept` gate (`_mayMaintain`).
        expect(
          deptHomeCaps.any((x) => me.may(x, campus: 'goa', scope: 'CS')),
          isTrue,
        );
      });
    }
  });

  testWidgets('Post notices with no notice reach shows no Notices tile', (
    t,
  ) async {
    for (final lens in [false, true]) {
      as(
        _role({Capability.postNotices}, 'goa', 'all', noticeDepts: const []),
        lens: lens,
      );
      expect(effectiveRoles.reach(Capability.postNotices), isEmpty);
      expect(effectiveRoles.may(Capability.postNotices), isFalse);
      await show(t, const AdminHomeTiles());
      expect(find.text('Notices'), findsNothing, reason: 'lens $lens');
    }
  });

  // 25 Controls rows × 3 scopes × direct holder and Open as lens.
  for (final c in controlsCaps) {
    for (final (campus, dept) in [('all', 'all'), ('goa', 'all'), ('goa', 'CS')]) {
      for (final lens in [false, true]) {
        final who = '${lens ? 'Open as' : 'holder'} $campus/$dept';
        testWidgets('${c.name} ($who) opens exactly its tile', (t) async {
          final role = _role({c}, campus, dept);
          as(role, lens: lens);
          await show(t, const AdminHomeTiles());
          for (final MapEntry(key: door, value: titles) in _tiles.entries) {
            for (final s in titles) {
              expect(
                find.text(s),
                door == c.door ? findsWidgets : findsNothing,
                reason: '$s for ${c.name}',
              );
            }
          }
          if (c.door == CapabilityDoor.courseTools) {
            String? went;
            final router = GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => const CourseToolsPage()),
                GoRoute(
                  path: '/:a/:b/:c',
                  builder: (_, s) {
                    went = s.uri.path;
                    return const SizedBox();
                  },
                ),
              ],
            );
            await t.pumpWidget(MaterialApp.router(routerConfig: router));
            await t.pumpAndSettle();
            expect(find.byType(CardRow), findsWidgets, reason: 'empty card');
            final byDept = find.text('By department');
            if (byDept.evaluate().isNotEmpty) {
              await t.tap(byDept);
              await t.pumpAndSettle();
              // A CS role opens CS; a wider one the picker, never `.../all`.
              expect(
                went,
                dept == 'CS'
                    ? '/maintain/goa/CS'
                    : '/admin/course-tools/department',
              );
            }
          }
          if (c.door == CapabilityDoor.reviews) {
            await show(t, const ReviewsToolsPage());
            expect(
              find.text(
                c == Capability.moderateReviews
                    ? 'Review moderation'
                    : 'Compulsory reviews',
              ),
              findsOneWidget,
            );
            expect(find.byType(CardRow), findsOneWidget);
          }
        });
      }
    }
  }

  for (final campus in ['hyderabad', 'pilani']) {
    for (final lens in [false, true]) {
      testWidgets('a $campus timetable role opens its own campus '
          '(${lens ? 'Open as' : 'holder'})', (t) async {
        as(
          _role({Capability.publishTimetable}, campus, 'all'),
          lens: lens,
          home: campus,
        );
        await show(t, const AdminHomeTiles());
        expect(find.text('Timetable'), findsOneWidget);
        final start = firstReachedCampus(const [Capability.publishTimetable]);
        expect(start, campus);
        await show(
          t,
          TimetableHome(campus: start, store: TimetableAdminStore(db)),
        );
        expect(find.text('AT · ${campus.toUpperCase()}'), findsOneWidget);
        expect(find.byType(CampusPills), findsNothing);
      });
    }
  }

  testWidgets('claimElectives on a campus-wide or CS role shows Claim', (
    t,
  ) async {
    for (final dept in ['all', 'CS']) {
      for (final lens in [false, true]) {
        as(_role({Capability.claimElectives}, 'goa', dept), lens: lens);
        await show(t, const CourseToolsPage());
        expect(find.text('Claim a course'), findsOneWidget, reason: dept);
        expect(claimDepts(effectiveRoles, 'goa'), contains('CS'));
        if (dept == 'CS') {
          expect(claimDepts(effectiveRoles, 'goa'), ['CS']);
        }
      }
    }
  });

  testWidgets('Open as narrows the inner screens to the previewed role', (
    t,
  ) async {
    as(_role({Capability.moderateReviews}, 'goa', 'CS'), lens: true);
    await show(t, const CourseToolsPage());
    expect(find.text('By department'), findsNothing);
    expect(find.text('Merge professors'), findsNothing);
    expect(find.byType(CampusPills), findsNothing);
    await show(t, const ReviewsToolsPage());
    expect(find.text('Review moderation'), findsOneWidget);
    expect(find.text('Compulsory reviews'), findsNothing);
    expect(find.byType(CampusPills), findsNothing);
    await show(t, const ClaimCoursePage(campus: 'goa'));
    expect(claimDepts(effectiveRoles, 'goa'), isEmpty);
    await show(t, const DeptHome(campus: 'goa', dept: 'CS'));
    expect(find.text('Reviews'), findsOneWidget);
    for (final s in ['Professors', 'Resources', 'Course structures']) {
      expect(find.text(s), findsNothing, reason: s);
    }

    // Leaving the lens restores the owner's full set.
    viewAs.value = null;
    await show(t, const CourseToolsPage());
    expect(find.text('Merge professors'), findsOneWidget);
    expect(find.byType(CampusPills), findsOneWidget);
  });

  testWidgets('AdminHomeTiles rebuilds when the lens changes', (t) async {
    as(_role({Capability.publishTimetable}, 'goa', 'all'), lens: true);
    await show(t, const AdminHomeTiles());
    expect(find.text('Owners'), findsNothing);
    viewAs.value = null;
    await t.pumpAndSettle();
    expect(find.text('Owners'), findsOneWidget);
  });
}

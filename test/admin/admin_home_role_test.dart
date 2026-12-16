// Controls names the signed-in person's own role (tag and line), not "ADMIN".
import 'dart:io';

import 'package:cgpa_calculator/admin/admin_home.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _me = 'f20240001@goa.bits-pilani.ac.in';
final _far = DateTime.now().add(const Duration(days: 100));

Grant _grant(GrantRole role, String scope, {String? roleId}) => Grant(
  role: role,
  email: _me,
  name: 'Me',
  campus: role == GrantRole.admin ? 'all' : 'goa',
  scope: scope,
  active: true,
  expiresAt: _far,
  roleId: roleId,
);

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('hive_admin_home_role');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    await Hive.openBox<Course>(coursesBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  tearDown(() {
    roleStore = null;
    myRoles.value = MyRoles.none;
  });

  Future<void> open(WidgetTester t, MyRoles roles) async {
    roleStore = RoleStore(FakeFirebaseFirestore(), me: roles.email, myName: 'Me');
    myRoles.value = roles;
    await t.pumpWidget(
      MaterialApp(theme: AppPalette.light.materialTheme, home: const AdminHome()),
    );
    await t.pumpAndSettle();
  }

  const roleText = 'Controls shows only what your role may reach.';

  testWidgets('a course representative', (t) async {
    await open(t, MyRoles(email: _me, grants: [_grant(GrantRole.course, 'EEE F311')]));
    expect(find.text('CR'), findsOneWidget);
    // The card is dark: the CR tag's own dark ground would not show on it.
    expect(t.widget<TierTag>(find.byType(TierTag).first).strong, isFalse);
    expect(find.textContaining('Me — CR · EEE F311'), findsOneWidget);
    expect(find.text(roleText), findsOneWidget);
    expect(find.text('ADMIN'), findsNothing);
    expect(find.textContaining('appointments, every campus'), findsNothing);
  });

  testWidgets('a president', (t) async {
    await open(t, MyRoles(email: _me, grants: [_grant(GrantRole.dept, 'ELEC')]));
    expect(find.text('PRESIDENT'), findsOneWidget);
    expect(find.textContaining('Me — President · ELEC'), findsOneWidget);
    expect(find.text(roleText), findsOneWidget);
    expect(find.text('ADMIN'), findsNothing);
  });

  testWidgets('the highest of several roles', (t) async {
    await open(
      t,
      MyRoles(
        email: _me,
        grants: [
          _grant(GrantRole.course, 'EEE F311'),
          _grant(GrantRole.dept, 'ELEC'),
        ],
      ),
    );
    expect(find.text('PRESIDENT'), findsOneWidget);
    expect(find.text('CR'), findsNothing);
  });

  testWidgets('a custom role', (t) async {
    final defs = RoleDefs({
      ...RoleDefs.defaults().byId,
      'lead': const RoleDef(
        id: 'lead',
        name: 'Resources lead',
        tag: 'LEAD',
        caps: {},
        termDays: 365,
        builtin: false,
      ),
    });
    await open(
      t,
      MyRoles(
        email: _me,
        defs: defs,
        custom: _grant(GrantRole.custom, 'lead', roleId: 'lead'),
      ),
    );
    expect(find.text('RESOURCES LEAD'), findsOneWidget);
    expect(find.textContaining('Me — Custom role'), findsOneWidget);
    expect(find.text(roleText), findsOneWidget);
    expect(find.text('ADMIN'), findsNothing);
  });

  testWidgets('an admin keeps the admin card', (t) async {
    await open(t, MyRoles(email: _me, grants: [_grant(GrantRole.admin, 'all')]));
    expect(find.text('ADMIN'), findsOneWidget);
    expect(find.textContaining('appointments, every campus'), findsOneWidget);
    expect(find.textContaining('Admins appoint presidents'), findsOneWidget);
  });

  testWidgets('the owner keeps the owner card', (t) async {
    await open(t, const MyRoles(email: 'owner@example.com', owner: true));
    expect(find.text('OWNER'), findsOneWidget);
    expect(find.textContaining('every campus, every department'), findsOneWidget);
    expect(find.textContaining('Owners publish'), findsOneWidget);
  });
}

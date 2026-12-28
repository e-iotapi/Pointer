// Stage 2 PR 2B: a custom role's notice reach (`noticeDepts`) is the owner's
// alone (firestore/rules/10_roles_config.rules): owners set and clear it,
// anyone else never sends it on create and keeps it unchanged on update.
import 'dart:io';

import 'package:cgpa_calculator/admin/roles_page.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _ownerMail = 'owner@example.com';
const _adminMail = 'f20200001@pilani.bits-pilani.ac.in';
final _far = DateTime.now().add(const Duration(days: 100));

void main() {
  late Directory dir;
  late FakeFirebaseFirestore db;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('hive_roles_notice_depts');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    await Hive.openBox<Course>(coursesBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() => db = FakeFirebaseFirestore());

  RoleStore owner() => RoleStore(db, me: _ownerMail, myName: 'Owner');
  RoleStore admin() => RoleStore(db, me: _adminMail, myName: 'Admin');

  Future<Map<String, dynamic>> doc(String id) async =>
      (await db.collection('roles').doc(id).get()).data()!;

  Future<String> save(
    RoleStore s, {
    String? id,
    List<String>? noticeDepts,
    required bool isOwner,
  }) => s.saveCustomRole(
    id: id,
    name: 'Notices lead',
    caps: {Capability.postNotices},
    termDays: 100,
    campus: 'goa',
    dept: 'all',
    noticeDepts: noticeDepts,
    isOwner: isOwner,
  );

  group('saveCustomRole', () {
    test('an owner creates, updates and clears noticeDepts', () async {
      final id = await save(
        owner(),
        noticeDepts: ['CS', 'ELEC'],
        isOwner: true,
      );
      expect((await doc(id))['noticeDepts'], ['CS', 'ELEC']);
      await save(owner(), id: id, noticeDepts: ['all'], isOwner: true);
      expect((await doc(id))['noticeDepts'], ['all']);
      await save(owner(), id: id, noticeDepts: const [], isOwner: true);
      expect((await doc(id)).containsKey('noticeDepts'), isFalse);
      final empty = await save(owner(), noticeDepts: const [], isOwner: true);
      expect((await doc(empty)).containsKey('noticeDepts'), isFalse);
    });

    test('an owner passing no list keeps the stored one', () async {
      final id = await save(owner(), noticeDepts: ['CS'], isOwner: true);
      await save(owner(), id: id, isOwner: true);
      expect((await doc(id))['noticeDepts'], ['CS']);
    });

    test('a non-owner never sends noticeDepts on create', () async {
      final id = await save(admin(), noticeDepts: ['all'], isOwner: false);
      expect((await doc(id)).containsKey('noticeDepts'), isFalse);
    });

    test('a non-owner update keeps noticeDepts exactly', () async {
      final id = await save(
        owner(),
        noticeDepts: ['ELEC', 'CS'],
        isOwner: true,
      );
      await save(admin(), id: id, noticeDepts: ['all'], isOwner: false);
      expect((await doc(id))['noticeDepts'], ['ELEC', 'CS']);
      await save(admin(), id: id, noticeDepts: const [], isOwner: false);
      expect((await doc(id))['noticeDepts'], ['ELEC', 'CS']);

      final bare = await save(owner(), isOwner: true);
      await save(admin(), id: bare, noticeDepts: ['CS'], isOwner: false);
      expect((await doc(bare)).containsKey('noticeDepts'), isFalse);
    });

    test('a non-owner update keeps a stored empty list verbatim', () async {
      final id = await save(owner(), isOwner: true);
      await db.collection('roles').doc(id).update({'noticeDepts': []});
      await save(admin(), id: id, noticeDepts: ['CS'], isOwner: false);
      expect((await doc(id))['noticeDepts'], isEmpty);
      expect((await doc(id)).containsKey('noticeDepts'), isTrue);
      // An owner's empty list still clears it.
      await save(owner(), id: id, noticeDepts: const [], isOwner: true);
      expect((await doc(id)).containsKey('noticeDepts'), isFalse);
    });

    test('roleDefs and the device cache carry noticeDepts', () async {
      final id = await save(owner(), noticeDepts: ['CS'], isOwner: true);
      final defs = await owner().roleDefs();
      expect(defs[id]!.noticeDepts, ['CS']);
      final back = RoleStore.decodeDefs(RoleStore.encodeDefs(defs));
      expect(back[id]!.noticeDepts, ['CS']);
    });

    test('fromDocs dedupes and drops non-strings', () {
      final d = RoleDefs.fromDocs(null, {
        'r': {
          'name': 'X',
          'caps': ['postNotices'],
          'noticeDepts': ['CS', 'CS', 3, 'ME'],
        },
      });
      expect(d['r']!.noticeDepts, ['CS', 'ME']);
      expect(RoleDefs.defaults()['admin']!.noticeDepts, isEmpty);
    });
  });

  group('RoleEditor › Notice reach', () {
    setUp(() {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.physicalSize = const Size(800, 5000);
      view.devicePixelRatio = 1;
    });

    tearDown(() {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
      roleStore = null;
      myRoles.value = MyRoles.none;
    });

    void signIn(String email, {bool isOwner = false}) {
      roleStore = RoleStore(db, me: email, myName: 'Me');
      myRoles.value = MyRoles(
        email: email,
        owner: isOwner,
        grants:
            isOwner
                ? const []
                : [
                  Grant(
                    role: GrantRole.admin,
                    email: email,
                    name: 'Ad Min',
                    campus: 'all',
                    scope: 'all',
                    active: true,
                    expiresAt: _far,
                  ),
                ],
      );
    }

    Future<void> open(WidgetTester t, String id) async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: RoleEditor(id: id),
        ),
      );
      await t.pumpAndSettle();
    }

    Finder box(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(CardRow)),
      matching: find.byType(Checkbox),
    );

    Future<void> tapBox(WidgetTester t, String label) async {
      await t.ensureVisible(box(label));
      await t.tap(box(label));
      await t.pump();
    }

    Future<void> saveRole(WidgetTester t) async {
      await t.tap(find.text('Save role'));
      await t.pumpAndSettle();
    }

    testWidgets('shows only when Post notices is ticked', (t) async {
      signIn(_ownerMail, isOwner: true);
      await open(t, 'new');
      expect(find.text('NOTICE REACH'), findsNothing);
      await tapBox(t, 'Post notices');
      expect(find.text('NOTICE REACH'), findsOneWidget);
      await tapBox(t, 'Post notices');
      expect(find.text('NOTICE REACH'), findsNothing);
    });

    testWidgets('an owner picks departments, or the whole campus', (t) async {
      signIn(_ownerMail, isOwner: true);
      await open(t, 'new');
      await t.enterText(find.byType(EditableText).first, 'Notices lead');
      await tapBox(t, 'Post notices');
      await tapBox(t, 'Electronics');
      await tapBox(t, 'Computer Science');
      await saveRole(t);
      final id = (await db.collection('roles').get()).docs.single.id;
      expect((await doc(id))['noticeDepts'], ['CS', 'ELEC']);

      await open(t, id);
      expect(t.widget<Checkbox>(box('Computer Science')).value, isTrue);
      await tapBox(t, 'Whole campus');
      // Whole campus replaces the departments and hides their boxes.
      expect(box('Computer Science'), findsNothing);
      await saveRole(t);
      expect((await doc(id))['noticeDepts'], ['all']);
    });

    testWidgets('an admin sees the reach read-only, and saving keeps it', (
      t,
    ) async {
      final id = await save(owner(), noticeDepts: ['CS'], isOwner: true);
      signIn(_adminMail);
      await open(t, id);
      expect(find.text('NOTICE REACH'), findsOneWidget);
      expect(find.text('Computer Science'), findsOneWidget);
      expect(
        find.text('Only owners set where a role may post notices.'),
        findsOneWidget,
      );
      expect(box('Whole campus'), findsNothing);
      await saveRole(t);
      expect((await doc(id))['noticeDepts'], ['CS']);
    });

    testWidgets('an admin editing a role with no reach sees None yet', (
      t,
    ) async {
      final id = await save(owner(), isOwner: true);
      signIn(_adminMail);
      await open(t, id);
      expect(find.text('None yet'), findsOneWidget);
      await saveRole(t);
      expect((await doc(id)).containsKey('noticeDepts'), isFalse);
    });
  });
}

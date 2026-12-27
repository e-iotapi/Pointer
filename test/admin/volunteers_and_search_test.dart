// PR H3: Controls › Course tools › By course searches code, course name and
// professor; Roster › Volunteers and People keep a president to their own
// department and give wider reach an "All departments" view.
import 'package:cgpa_calculator/admin/open_as.dart';
import 'package:cgpa_calculator/admin/people.dart';
import 'package:cgpa_calculator/admin/volunteers.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';

void main() {
  setUpAll(() async {
    await seedAll();
    // A CS offer beside the seeded ELEC ones (EEE F212).
    await sharedDb
        .collection('volunteers')
        .doc('goa_CS F211_f20240103@goa.bits-pilani.ac.in')
        .set({
          'name': 'Tara Rao',
          'email': 'f20240103@goa.bits-pilani.ac.in',
          'campus': 'goa',
          'courseId': 'CS F211',
          'dept': 'CS',
          'term': term,
          'open': true,
          'createdAt': Timestamp.fromDate(DateTime.now()),
        });
  });

  tearDown(() {
    roleStore = null;
    myRoles.value = MyRoles.none;
  });

  /// [page] as [who]; a bare tab is wrapped in a scrolling Scaffold.
  Future<void> show(WidgetTester t, As who, Widget page) async {
    roleStore = RoleStore(sharedDb, me: who.email, myName: who.name);
    myRoles.value = who.roles;
    t.view.physicalSize = const Size(780, 3200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home:
            page is VolunteersTab
                ? Scaffold(body: SingleChildScrollView(child: page))
                : page,
      ),
    );
    await settle(t);
  }

  Future<void> search(WidgetTester t, String q) async {
    await t.enterText(
      find.descendant(
        of: find.byType(SearchBox),
        matching: find.byType(TextField),
      ),
      q,
    );
    await settle(t);
  }

  Finder row(String code) => find.textContaining(code, findRichText: true);

  group('ViewAsCoursePage', () {
    testWidgets('matches by course name, code and professor', (t) async {
      roleStore = RoleStore(sharedDb, me: As.owner.email, myName: 'Owner');
      myRoles.value = As.owner.roles;
      t.view.physicalSize = const Size(780, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: const ViewAsCoursePage(tools: true),
        ),
      );
      await settle(t);
      expect(find.text('Code, course name, or professor'), findsOneWidget);
      expect(row('CS F372'), findsOneWidget);
      expect(row('EEE F211'), findsOneWidget);

      await search(t, 'operating');
      expect(row('CS F372'), findsOneWidget);
      expect(row('EEE F211'), findsNothing);

      await search(t, 'eeef211');
      expect(row('EEE F211'), findsOneWidget);
      expect(row('CS F372'), findsNothing);

      await search(t, 'Iyer');
      expect(row('EEE F211'), findsOneWidget);
      expect(row('CS F372'), findsNothing);

      await search(t, 'os');
      expect(row('CS F372'), findsOneWidget);

      await search(t, 'zzzz');
      expect(find.text('No course matches.'), findsOneWidget);
    });
  });

  group('VolunteersTab', () {
    testWidgets('a president sees their own department, no picker', (t) async {
      await show(t, As.president, const VolunteersTab(campus: 'goa'));
      expect(find.byType(SelectRow), findsNothing);
      expect(find.textContaining('EEE F212'), findsOneWidget);
      expect(find.textContaining('CS F211'), findsNothing);
    });

    testWidgets('wider reach opens on All, then filters to one', (t) async {
      await show(t, As.owner, const VolunteersTab(campus: 'goa'));
      expect(find.text('All departments'), findsOneWidget);
      expect(find.textContaining('EEE F212'), findsOneWidget);
      expect(find.textContaining('CS F211'), findsOneWidget);

      await t.tap(find.byType(SelectRow));
      await settle(t);
      expect(find.text('All departments'), findsNWidgets(2));
      await t.tap(find.text(departmentName('CS')).last);
      await settle(t);
      expect(find.textContaining('CS F211'), findsOneWidget);
      expect(find.textContaining('EEE F212'), findsNothing);
    });

    test('openOffers sums every reached department', () async {
      roleStore = RoleStore(sharedDb, me: As.owner.email, myName: 'Owner');
      myRoles.value = As.owner.roles;
      expect(await openOffers('goa'), 3);
      myRoles.value = As.president.roles;
      roleStore = RoleStore(sharedDb, me: presEmail, myName: 'Meera');
      expect(await openOffers('goa'), 2);
    });
  });

  group('AdminPeople', () {
    testWidgets('a president sees their own department only', (t) async {
      await show(t, As.president, const AdminPeople());
      expect(find.text('Meera Iyer'), findsOneWidget); // ELEC president
      expect(find.text('Ishita Menon'), findsOneWidget); // EEE F211 CR
      expect(find.text('Rohan Deshpande'), findsNothing); // CS president
      expect(find.text('Arjun Rao'), findsNothing); // CS F372 CR
    });

    testWidgets('the owner sees All', (t) async {
      await show(t, As.owner, const AdminPeople());
      for (final n in [
        'Meera Iyer',
        'Ishita Menon',
        'Rohan Deshpande',
        'Arjun Rao',
      ]) {
        expect(find.text(n), findsOneWidget, reason: n);
      }
    });

    test('peopleScope: one department for a president, none for wider', () {
      expect(peopleScope(As.president.roles), (campus: 'goa', dept: 'ELEC'));
      expect(peopleScope(As.owner.roles), isNull);
      expect(peopleScope(As.admin.roles), isNull);
    });
  });
}

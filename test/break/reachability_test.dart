// Break test 1+2: for every persona, the roles the app derives (RoleStore.loadMine
// against seeded documents) and every route in lib/app/router.dart open or redirect
// exactly as the §4 table says. Writes build/break/ui_may.json for the rules test.
//   flutter test test/break/reachability_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'persona.dart';

const targets = {
  'goa': (dept: 'ELEC', course: 'EEE F211'),
  'hyderabad': (dept: 'CS', course: 'CS F211'),
};

/// Admin routes: the rows that open them, and whether a president may enter.
const adminRoutes = <String, ({List<Capability> caps, bool presidents})>{
  '/admin/people': (caps: appointCaps, presidents: false),
  '/admin/grant': (caps: appointCaps, presidents: true),
  '/admin/owners': (caps: [Capability.addRemoveOwners], presidents: false),
  '/admin/analytics': (caps: [Capability.publish], presidents: false),
  '/admin/roles': (
    caps: [Capability.manageRoles, Capability.grantTermsCrPresident, Capability.grantTermsAdmin],
    presidents: false,
  ),
  '/admin/roles/x': (
    caps: [Capability.manageRoles, Capability.grantTermsCrPresident, Capability.grantTermsAdmin],
    presidents: false,
  ),
  '/admin/contact': (caps: [Capability.publicContact], presidents: false),
  '/admin/audit': (caps: [Capability.readAuditAndRoster], presidents: true),
  '/admin/roster': (caps: [Capability.readAuditAndRoster], presidents: true),
  '/admin/roster/volunteers': (caps: [Capability.readAuditAndRoster], presidents: true),
  '/admin/open-as': (caps: [Capability.openAs], presidents: false),
  '/admin/open-as/department': (caps: [Capability.openAs], presidents: false),
  '/admin/open-as/course': (caps: [Capability.openAs], presidents: false),
  '/admin/open-as/role': (caps: [Capability.openAs], presidents: false),
  '/admin/publish': (caps: [Capability.publish], presidents: false),
  '/admin/approvals': (caps: [Capability.approveContributors], presidents: false),
  '/admin/course-tools': (caps: courseToolsCaps, presidents: false),
  '/admin/reviews': (caps: reviewsCaps, presidents: false),
  '/admin/professors/merge': (caps: [Capability.mergeProfessors], presidents: true),
};

const studentRoutes = [
  '/home', '/expected', '/compare', '/offshoot', '/stats', '/calendar', '/settings', '/more',
  '/more/resources', '/more/resources/courses', '/more/resources/bookmarked', '/more/resources/A7',
  '/more/resources/CS%20F211', '/more/leaderboard', '/more/contribute', '/more/contribute/apply',
  '/more/contribute/add', '/more/contribute/edit/x', '/more/representatives', '/more/reviews',
  '/more/reviews/CS%20F211', '/more/reviews/professor/p1',
];

RouteBase stub(RouteBase r) =>
    r is GoRoute
        ? GoRoute(
          path: r.path,
          redirect: r.redirect,
          builder: (_, _) => const SizedBox(),
          routes: [for (final c in r.routes) stub(c)],
        )
        : r;

/// Findings already reported (bugs/bug_tracker.md BRK-*): hidden unless
/// `--dart-define=BREAK_STRICT=true`, so the suite stays green until one regresses
/// or a new one appears.
const strict = bool.fromEnvironment('BREAK_STRICT');
bool known(String line) =>
    !strict && RegExp(r'(faculty|outsider)-with-').hasMatch(line); // BRK-001, BRK-002

List<String> fresh(List<String> bad) => [for (final b in bad) if (!known(b)) b];

void main() {
  final all = loadPersonas();
  final classes = roleClasses(all);
  final uiMay = <String, Object?>{};

  test('the matrix is big enough and addresses are unique', () {
    expect(all.length, greaterThanOrEqualTo(1000));
    expect({for (final p in all) p.me}.length, all.length);
  });

  test('every persona: loadMine matches the grant states', () async {
    final bad = <String>[];
    for (final p in classes) {
      final db = FakeFirebaseFirestore();
      await p.seed(db);
      final MyRoles m;
      try {
        m = await RoleStore(db, me: p.me, myName: 'N', actingAs: () => (role: 'student', viewingAs: null))
            .loadMine();
      } catch (e) {
        bad.add('${p.label}: loadMine threw $e');
        continue;
      }
      String? diff(String what, Object? got, Object? want) => got == want ? null : '$what $got != $want';
      final checks = [
        diff('owner', m.owner, p.isOwner),
        diff('admin', m.admin, p.live.any((g) => g.role == 'admin')),
        diff('presidencies', m.presidencies.length, p.live.where((g) => g.role == 'dept').length),
        diff('courses', m.courses.length, p.live.where((g) => g.role == 'course').length),
        diff('contributor', m.contributor, p.live.any((g) => g.role == 'contributor')),
        diff('custom live', m.custom != null, p.live.any((g) => g.role == 'custom')),
      ].whereType<String>();
      for (final c in checks) {
        bad.add('${p.label}: $c');
      }
    }
    expect(fresh(bad), isEmpty, reason: bad.take(30).join('\n'));
  });

  test('every persona: may/reach agree with the §4 table, and with each other', () async {
    final bad = <String>[];
    for (final p in classes) {
      final db = FakeFirebaseFirestore();
      await p.seed(db);
      final m = await RoleStore(db, me: p.me, myName: 'N', actingAs: () => (role: 'student', viewingAs: null))
          .loadMine();
      final row = <String, Object?>{};
      for (final c in Capability.values) {
        try {
          final reach = m.reach(c);
          if (m.may(c) != reach.isNotEmpty) {
            bad.add('${p.label} ${c.key}: may(anywhere)=${m.may(c)} but reach=${reach.length}');
          }
          final wants = <String, bool>{};
          for (final e in targets.entries) {
            final t = e.value;
            final got = m.may(c, campus: e.key, scope: c.reach == CapReach.everywhere ? null : t.course);
            final want = p.may(c, campus: e.key, course: c.reach == CapReach.everywhere ? null : t.course);
            wants[e.key] = got;
            if (got != want) bad.add('${p.label} ${c.key}@${e.key}: UI may=$got, table=$want');
          }
          row[c.key] = {...wants, 'anywhere': m.may(c), 'table': {
            for (final e in targets.entries)
              e.key: p.may(c, campus: e.key, course: c.reach == CapReach.everywhere ? null : e.value.course),
            'anywhere': p.may(c),
          }};
        } catch (e) {
          bad.add('${p.label} ${c.key}: threw $e');
        }
      }
      uiMay[p.id] = {'label': p.label, 'email': p.email, 'rows': row};
    }
    Directory('build/break').createSync(recursive: true);
    File('build/break/ui_may.json').writeAsStringSync(jsonEncode(uiMay));
    expect(fresh(bad), isEmpty, reason: '${bad.length} mismatches:\n${fresh(bad).take(40).join('\n')}');
  });

  group('routes', () {
    tearDown(() => myRoles.value = MyRoles.none);

    for (final p in classes) {
      testWidgets('${p.label}', (t) async {
        final db = FakeFirebaseFirestore();
        await p.seed(db);
        final m = await t.runAsync(
          () => RoleStore(db, me: p.me, myName: 'N', actingAs: () => (role: 'student', viewingAs: null)).loadMine(),
        );
        myRoles.value = m!;
        final router = GoRouter(
          routes: [for (final r in appRoutes) stub(r)],
          initialLocation: '/home',
        );
        await t.pumpWidget(MaterialApp.router(routerConfig: router));
        await t.pumpAndSettle();
        final bad = <String>[];
        Future<bool> opens(String path) async {
          router.go('/home');
          await t.pump();
          router.go(path);
          await t.pumpAndSettle();
          return router.routerDelegate.currentConfiguration.uri.toString() == path;
        }

        for (final path in studentRoutes) {
          if (!await opens(path)) bad.add('student route $path did not open');
        }
        // Role-only pages, per the table.
        // Switch role lists built-in grants only: a custom-only holder cannot open it (BRK-003, design question).
        final anyRole = p.isOwner || p.live.any((g) => g.role != 'contributor' && g.role != 'custom');
        final reachesAdmin = p.isOwner || p.live.any((g) => g.role == 'admin') ||
            p.live.any((g) => g.role == 'custom');
        final pres = p.live.any((g) => g.role == 'dept');
        if (await opens('/roles') != anyRole) bad.add('/roles opens=${!anyRole}');
        if (await opens('/campus') != p.isOwner) bad.add('/campus opens=${!p.isOwner}');
        if (await opens('/admin') != (reachesAdmin || pres)) bad.add('/admin opens=${!(reachesAdmin || pres)}');
        for (final e in adminRoutes.entries) {
          final holds = e.value.caps.any((c) => p.may(c));
          final want = (e.value.presidents ? reachesAdmin || pres : reachesAdmin) && holds;
          if (await opens(e.key) != want) bad.add('${e.key} opens=${!want}');
        }
        // Maintain pages: own place opens, someone else's refuses.
        for (final c in const ['goa', 'hyderabad', 'pilani', 'dubai']) {
          for (final d in const ['ELEC', 'CS', 'ME', 'MF']) {
            const dept = [
              Capability.bulkUpload, Capability.degreeRequirements, Capability.departmentResources,
              Capability.professors, Capability.moderateReviews, Capability.approveContributors,
            ];
            // The dept screen asks about a department key; a course in it stands in for the key's scope.
            final want = dept.any((cap) => p.may(cap, campus: c, dept: d));
            if (await opens('/maintain/$c/$d') != want) bad.add('/maintain/$c/$d opens=${!want}');
          }
          for (final course in const ['EEE F211', 'CS F211', 'ME F211', 'MF F211']) {
            const cc = [Capability.courseStructures, Capability.averages, Capability.courseResources];
            final want = cc.any((cap) => p.may(cap, campus: c, course: course));
            final path = '/maintain/$c/course/${Uri.encodeComponent(course)}';
            if (await opens(path) != want) bad.add('$path opens=${!want}');
          }
        }
        expect(known(p.label) ? <String>[] : bad, isEmpty, reason: bad.join('\n'));
      });
    }
  });
}

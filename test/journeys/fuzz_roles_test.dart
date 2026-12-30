@Tags(['journey', 'fuzz'])
library;

// Seeded role changes (owner, admin, presidents, CRs, any mix, on either
// campus's address) and visits to the role-gated screens. The oracle is
// contracts/capabilities.json read as the owner wrote it: a cell starting
// with ✓ grants the row, "own campus" limits an admin to their address's
// campus, a president's or CR's grant counts on their own campus only and
// in its scope. After every role change the screen already open must close
// to Home if it is no longer allowed, and every visit must land where the
// oracle says.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fuzz.dart';
import 'harness.dart';

final _table = {
  for (final r
      in (jsonDecode(File('contracts/capabilities.json').readAsStringSync())
              as Map)['capabilities']
          as List)
    (r as Map)['label'] as String: r.cast<String, String>(),
};

final _grantPool = [adminGrant, presGrant, pres2Grant, crGrant, cr2Grant];
const _emails = [studentEmail, adminEmail];

/// Who is signed in, as the fuzzer sets it.
typedef Who = ({bool owner, String email, List<Grant> grants});

String? _campusOf(String email) =>
    RegExp(r'@(goa|hyderabad|pilani)\.').firstMatch(email)?.group(1);

/// The JSON oracle for one person.
class _Oracle {
  _Oracle(this.who);
  final Who who;

  String? get home => _campusOf(who.email);
  Iterable<Grant> _honoured(GrantRole r) => who.grants.where(
    (g) => g.role == r && (g.campus == 'all' || g.campus == home),
  );
  bool get admin => _honoured(GrantRole.admin).isNotEmpty;

  bool _tick(String role, Capability c) =>
      _table[c.label]![role]!.startsWith('✓');

  /// The row is open to them somewhere (an admin screen's gate).
  bool reaches(Capability c) =>
      who.owner ||
      (admin && _tick('admin', c)) ||
      (_tick('president', c) && _honoured(GrantRole.dept).isNotEmpty) ||
      (_tick('cr', c) && _honoured(GrantRole.course).isNotEmpty);

  /// The row is open to them on [campus] for [scope] (a department key or a
  /// course id): the /maintain screens' gate.
  bool mayAt(Capability c, String campus, String scope) {
    if (who.owner) return true;
    final ownOnly = _table[c.label]!['admin']!.contains('own campus');
    if (admin && _tick('admin', c) && (!ownOnly || campus == home)) {
      return true;
    }
    // EEE, ECE and INSTR courses belong to ELEC, FIN to ECON (§4).
    final dept = scope.contains(' ') ? deptOf(scope) : scope;
    // "own campus" in a president's or CR's cell: their whole campus, not
    // only their department or course.
    bool wide(String role) => _table[c.label]![role]!.contains('own campus');
    return (_tick('president', c) &&
            _honoured(GrantRole.dept).any(
              (g) =>
                  g.campus == campus &&
                  (wide('president') || g.scope == scope || g.scope == dept),
            )) ||
        (_tick('cr', c) &&
            _honoured(GrantRole.course).any(
              (g) => g.campus == campus && (wide('cr') || g.scope == scope),
            ));
  }

  bool get controls => who.owner || controlsCaps.any(reaches);
  bool any(Iterable<Capability> cs) => cs.any(reaches);

  bool allows(String route) => switch (route) {
    '/calendar' || '/home' => true,
    '/roles' =>
      who.owner || GrantRole.values.any((r) => _honoured(r).isNotEmpty),
    '/campus' => who.owner,
    '/admin' => controls,
    '/admin/owners' => controls && any([Capability.addRemoveOwners]),
    '/admin/open-as' => controls && any([Capability.openAs]),
    '/admin/notices' => controls && any([Capability.postNotices]),
    '/admin/people' => controls && any(appointCaps),
    '/admin/roles' => controls && any(rolesCaps),
    '/admin/contact' => controls && any([Capability.publicContact]),
    '/admin/audit' => controls && any([Capability.readAuditAndRoster]),
    _ when route.startsWith('/maintain/') => _maintain(route),
    _ => throw ArgumentError(route),
  };

  bool _maintain(String route) {
    final p = Uri.parse(route).pathSegments;
    if (p[2] == 'course') {
      return courseToolsCourseCaps.any((c) => mayAt(c, p[1], p[3]));
    }
    if (who.owner) return true;
    final campus = p[1], dept = p[2];
    final deptData = deptHomeCaps.where(
      (c) =>
          c != Capability.readAuditAndRoster &&
          c != Capability.approveContributors,
    );
    if (deptData.any((c) => mayAt(c, campus, dept))) return true;
    if (_honoured(
          GrantRole.dept,
        ).any((g) => g.campus == campus && g.scope == dept) &&
        mayAt(Capability.approveContributors, campus, dept)) {
      return true;
    }
    return false;
  }
}

const _routes = [
  '/calendar',
  '/roles',
  '/campus',
  '/admin',
  '/admin/owners',
  '/admin/open-as',
  '/admin/notices',
  '/admin/people',
  '/admin/roles',
  '/admin/contact',
  '/admin/audit',
  '/maintain/goa/ELEC',
  '/maintain/goa/CS',
  '/maintain/hyderabad/CS',
  '/maintain/goa/course/CS%20F372',
  '/maintain/goa/course/EEE%20F211',
];

enum Kind { roles, visit }

typedef Act = ({Kind kind, int a});

Act _gen(Random r, int i) => (
  kind: r.nextInt(3) == 0 ? Kind.roles : Kind.visit,
  a: r.nextInt(1 << 12),
);

Who _who(int a) => (
  owner: a % 7 == 0,
  email: _emails[(a >> 1) % 2],
  grants: [
    for (final (i, g) in _grantPool.indexed)
      if ((a >> (2 + i)) & 1 == 1) g,
  ],
);

String _show(Act x) => switch (x.kind) {
  Kind.visit => 'visit ${_routes[x.a % _routes.length]}',
  Kind.roles => () {
    final w = _who(x.a);
    return 'roles(${w.owner ? 'owner, ' : ''}${w.email.split('@').last}, '
        '${w.grants.map((g) => '${g.role.name}:${g.campus}/${g.scope}').join(' ')})';
  }(),
};

void main() {
  test('the oracle reads the table the app enforces', () {
    // Every row the routes use has a JSON row with all four columns.
    for (final c in Capability.values) {
      expect(
        _table[c.label]?.keys,
        containsAll(['owner', 'admin', 'president', 'cr']),
      );
    }
    final student = _Oracle((owner: false, email: studentEmail, grants: []));
    expect(
      [
        for (final r in _routes)
          if (student.allows(r)) r,
      ],
      ['/calendar'],
    );
    final owner = _Oracle((owner: true, email: studentEmail, grants: []));
    expect(_routes.every(owner.allows), isTrue);
  });

  journeyTest('fuzz: role changes and gated screens follow the table', (
    t,
  ) async {
    await runFuzz<Act>(
      flow: 'fuzz-roles',
      seed: fuzzSeed(20261230),
      steps: fuzzSteps(24),
      gen: _gen,
      describe: _show,
      execute: (acts) async {
        final h = await JourneyHarness.boot(
          t,
          flow: 'fuzz-roles',
          initialRoute: '/calendar',
        );
        // Admin screens' own a11y gaps are the admin journey's business;
        // this one is about where each role lands.
        h.uiChecks = false;
        Who who = (owner: false, email: studentEmail, grants: const []);
        var at = '/calendar';
        for (final (i, x) in acts.indexed) {
          switch (x.kind) {
            case Kind.roles:
              who = _who(x.a);
              await h.step('#$i ${_show(x)}', () async {
                myRoles.value = MyRoles(
                  email: who.email,
                  owner: who.owner,
                  grants: who.grants,
                );
              });
              // The open screen re-checks its gate.
              if (!_Oracle(who).allows(at)) at = '/home';
            case Kind.visit:
              final r = _routes[x.a % _routes.length];
              await h.step('#$i ${_show(x)}', () => h.go(r));
              at = _Oracle(who).allows(r) ? r : '/home';
          }
          h.expectRoute(at);
        }
      },
    );
  });
}

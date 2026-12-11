// A persona from personas.json, built into the real app's inputs: Firestore
// documents for RoleStore.loadMine, and the expected answers worked out from
// the document's own words (the capability table via `can`, plus Decision 11), not
// from MyRoles.
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const liveStates = {'live', 'soon', 'handed'};
const expiryDays = {'live': 100, 'soon': 2, 'expired': -3, 'revoked': 100, 'handed': 1};
// The rows only a holder's own campus may use (Decision 11), from the rules' campusData().
// approveContributors is not one: the built-in admin approves on every campus (R3, QA-24, 8b-13).
const ownCampusRows = {
  Capability.mergeProfessors, Capability.courseStructures, Capability.bulkUpload,
  Capability.degreeRequirements, Capability.departmentResources, Capability.courseResources,
  Capability.averages, Capability.professors, Capability.moderateReviews,
  Capability.claimElectives, Capability.reviewGateSwitch,
  Capability.publishTimetable, Capability.publishDirectly, Capability.contribute,
};

class PGrant {
  PGrant(Map m)
    : role = m['role'] as String,
      campus = m['campus'] as String,
      scope = m['scope'] as String,
      state = m['state'] as String,
      secretary = m['secretary'] == true,
      programme = m['programme'] as String?,
      roleId = m['roleId'] as String?;
  final String role, campus, scope, state;
  final bool secretary;
  final String? programme, roleId;
  bool get live => liveStates.contains(state);
}

class PRole {
  PRole(Map m)
    : id = m['id'] as String,
      caps = {for (final c in m['caps'] as List) c as String},
      campus = m['campus'] as String,
      dept = m['dept'] as String;
  final String id, campus, dept;
  final Set<String> caps;
}

class Persona {
  Persona(Map m)
    : id = m['id'] as String,
      email = (m['email'] as String),
      kind = m['kind'] as String,
      state = m['state'] as String,
      activity = m['activity'] as String,
      owner = m['owner'] == true,
      ownerRevoked = m['ownerRevoked'] == true,
      student = m['student'] == true,
      grants = [for (final g in m['grants'] as List) PGrant(g as Map)],
      roles = [for (final r in m['roles'] as List) PRole(r as Map)];
  final String id, email, kind, state, activity;
  final bool owner, ownerRevoked, student;
  final List<PGrant> grants;
  final List<PRole> roles;

  /// What Firebase Auth hands the app: lower-case.
  String get me => email.toLowerCase();
  String? get home => campusOfAddress(me);
  bool get studentAddress => isStudentAddress(me);
  bool get isOwner => owner && !ownerRevoked;
  String get label => '$id $kind/$state/$email';

  /// Live grants the rules honour: built-in roles need a student address, and a president's or
  /// CR's grant must be on the address's own campus (Decision 11).
  Iterable<PGrant> get live => grants.where((g) {
    if (!g.live) return false;
    return switch (g.role) {
      'admin' => studentAddress,
      'dept' || 'course' => studentAddress && g.campus == home,
      _ => true,
    };
  });

  /// Writes this person's documents the way the app finds them.
  Future<void> seed(FirebaseFirestore db) async {
    if (owner) {
      await db.collection('owners').doc(me).set({'email': me, 'active': !ownerRevoked});
    }
    for (final r in roles) {
      await db.collection('roles').doc(r.id).set({
        'name': r.id, 'caps': r.caps.toList(), 'termDays': 365, 'campus': r.campus, 'dept': r.dept,
      });
    }
    for (final g in grants) {
      final id = g.role == 'custom'
          ? 'custom|$me'
          : '${g.role}|${g.campus}|${g.scope}|$me';
      await db.collection('grants').doc(id).set({
        'role': g.role, 'email': me, 'name': me, 'campus': g.campus, 'scope': g.scope,
        'active': g.state != 'revoked',
        'expiresAt': Timestamp.fromDate(
          g.role == 'contributor' ? DateTime(2100) : DateTime.now().add(Duration(days: expiryDays[g.state]!)),
        ),
        if (g.programme != null) 'programme': g.programme,
        if (g.secretary) 'secretary': true,
        if (g.roleId != null) 'roleId': g.roleId,
        if (g.role == 'contributor') 'dept': 'ELEC',
      });
    }
  }

  // ---- the expected answers ------------------------------------------------

  PRole? get customRole {
    final g = live.where((g) => g.role == 'custom').firstOrNull;
    return g == null ? null : roles.where((r) => r.id == g.roleId).firstOrNull;
  }

  /// Whether [c] is done at [campus]/[dept]/[course] (null = anywhere) by any
  /// live role, from the capability table.
  bool may(Capability c, {String? campus, String? dept, String? course}) {
    if (isOwner) return true;
    final target = dept ?? (course == null ? null : deptOf(course));
    final own = !ownCampusRows.contains(c) || campus == null || campus == home;
    for (final g in live) {
      switch (g.role) {
        case 'admin':
          if (can(Role.admin, c) && own) return true;
        case 'dept':
          if (!studentAddress || c.reach == CapReach.everywhere) break;
          final inCampus = campus == null || campus == g.campus;
          final inDept = c.reach == CapReach.campus || target == null || target == g.scope;
          if (can(Role.president, c, inScope: inCampus && inDept)) return true;
        case 'course':
          if (!studentAddress || c.reach == CapReach.everywhere) break;
          final inCampus = campus == null || campus == g.campus;
          final inCourse = c.reach == CapReach.campus || course == null || course == g.scope;
          if (can(Role.cr, c, inScope: inCampus && inCourse)) return true;
      }
    }
    final r = customRole;
    if (r != null && studentAddress && r.caps.contains(c.key)) {
      if (c.reach == CapReach.everywhere && !ownCampusRows.contains(c)) return true;
      if (campus != null && campus != home) return false;
      if (r.campus == 'all') return true;
      final d = c.reach == CapReach.campus || target == null ? 'all' : target;
      return r.campus == (campus ?? home) && (r.dept == 'all' || r.dept == d || d == 'all');
    }
    return false;
  }
}

/// The persona matrix, built on the fly by test/break/personas.mjs (nothing is stored).
List<Persona> loadPersonas() {
  final r = Process.runSync('node', ['test/break/personas.mjs', '--print']);
  if (r.exitCode != 0) {
    throw StateError('node test/break/personas.mjs --print failed: ${r.stderr}');
  }
  return [
    for (final m in (jsonDecode(r.stdout as String)['personas'] as List))
      Persona(m as Map),
  ];
}

/// One persona per role signature, in order (activity does not change roles).
List<Persona> roleClasses(List<Persona> all) {
  final seen = <String>{};
  return [
    for (final p in all)
      if (seen.add('${p.email.split('@').last}|${p.kind}|${p.state}|${p.owner}|${p.ownerRevoked}|'
          '${p.grants.map((g) => '${g.role}${g.campus}${g.scope}${g.state}${g.secretary}${g.roleId}')}')) p,
  ];
}

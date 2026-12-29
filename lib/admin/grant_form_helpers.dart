import 'package:cgpa_calculator/core/catalog/course_search.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';

/// The bottom action's words: "Grant" until an address resolves, then the
/// grant it will make, e.g. "Grant — president, ELEC Goa" (N18).
String grantLabel(
  GrantRole? role,
  String? scope,
  String? campus, {
  bool secretary = false,
  String? roleName,
}) {
  if (role == null || campus == null) return 'Grant';
  final where = campus == 'all' ? '' : ' ${campusName(campus)}';
  final dept = secretary ? 'secretary' : 'president';
  return switch (role) {
    GrantRole.admin => 'Grant — admin',
    GrantRole.dept when scope == genDept => 'Grant — electives$where',
    GrantRole.dept =>
      scope == null ? 'Grant — $dept' : 'Grant — $dept, $scope$where',
    GrantRole.course =>
      scope == null
          ? 'Grant — course manager'
          : 'Grant — course manager, $scope$where',
    GrantRole.contributor => 'Grant — contributor',
    GrantRole.custom => 'Grant — ${roleName ?? 'custom role'}',
  };
}

/// The tier pills. A secretary is a department grant with every president
/// right but handing over; appointed by owners, admins and presidents.
enum GrantTier {
  admin('Admin'),
  president('President'),
  secretary('Secretary'),
  course('CR'),
  electives('Electives');

  const GrantTier(this.label);
  final String label;

  GrantRole get role => switch (this) {
    admin => GrantRole.admin,
    president || secretary => GrantRole.dept,
    course => GrantRole.course,
    electives => GrantRole.dept,
  };
}

/// The short scope on a custom role's pill: its department, else its campus.
String rolePillScope(RoleDef d) =>
    d.dept != null && d.dept != 'all' ? d.dept! : campusName(d.campus ?? 'all');

/// "Electrical & Electronics, Goa": a custom role's scope, in words.
String roleScopeText(RoleDef d) {
  final dept = d.dept == null || d.dept == 'all' ? null : d.dept;
  final campus = d.campus ?? 'all';
  return [
    dept == null ? 'Every department' : departmentName(dept),
    campusName(campus),
  ].join(', ');
}

/// A course code with case and spacing ignored: "eee f211" is "EEEF211".
String bareCode(String code) => code.trim().toUpperCase().replaceAll(' ', '');

/// A code typed shows bare ids; a name typed shows "CODE · Title".
String coursePillLabel(CourseHit h, String typed) {
  if (bareCode(h.id).startsWith(bareCode(typed))) return h.id;
  final t = h.title.length > 24 ? '${h.title.substring(0, 23)}…' : h.title;
  return '${h.id} · $t';
}

/// Why [address] cannot hold [role]; null when it can. [me] is the
/// appointer, [custom] the custom role picked.
String? grantAddressRefusal(
  String address,
  GrantRole? role, {
  String? me,
  RoleDef? custom,
}) {
  final a = address;
  if (a.isEmpty || role == null) return null;
  if (role == GrantRole.admin) {
    return isBitsAddress(a) ? null : 'Admins hold a BITS address.';
  }
  if (!isStudentAddress(a)) {
    return 'Refused: this is not a student address. Presidents and CRs '
        'are students.';
  }
  if (role == GrantRole.custom && a == me) {
    return 'You cannot give yourself a custom role.';
  }
  final d = custom;
  if (role == GrantRole.custom &&
      d != null &&
      d.campus != 'all' &&
      d.campus != campusOfAddress(a)) {
    return '${d.name} is for ${campusName(d.campus ?? 'all')}; this address '
        'is on ${campusName(campusOfAddress(a) ?? '')}.';
  }
  return null;
}

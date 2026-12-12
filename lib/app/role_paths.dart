import 'dart:async';

import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart' show GrantRole;
import 'package:cgpa_calculator/core/roles/session.dart';

/// The pages a role works in; everything else is a student's.
const _rolePaths = ['/admin', '/maintain', '/roles', '/campus'];

/// Whether [location] is one of the role pages.
bool onRolePath(String location) =>
    _rolePaths.any((p) => location == p || location.startsWith('$p/'));

/// On a student page, a president or CR is a student again and an owner is
/// the owner again (not a role they opened as): Switch role and Open as hold
/// only while their pages are open.
void leaveRoleOutside(String location) {
  if (onRolePath(location)) return;
  // These open on Home (homeFor, Open as Student), so Home must not end them.
  final g = workingAs.value;
  final homeRole =
      g?.role == GrantRole.contributor || g?.role == GrantRole.custom;
  if (g != null && !homeRole) unawaited(setWorkingAs(null));
  if (!identical(viewAs.value, ViewAs.student)) viewAs.value = null;
}

/// Whether the signed-in person holds at least one of [caps] somewhere.
bool anyOf(Iterable<Capability> caps) =>
    caps.any((c) => myRoles.value.reach(c).isNotEmpty);

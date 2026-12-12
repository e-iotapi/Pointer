import 'package:cgpa_calculator/app/role_paths.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_seed.dart';

void main() {
  test('a student page drops the role; a role page keeps it', () {
    addTearDown(() => workingAs.value = null);
    workingAs.value = presGrant;
    for (final at in [
      '/admin',
      '/admin/x',
      '/maintain/goa/A3',
      '/maintain/goa/A3/professors/add',
      '/roles',
    ]) {
      leaveRoleOutside(at);
      expect(workingAs.value, presGrant, reason: at);
    }
    for (final at in [
      '/',
      '/reviews',
      '/reviews/compulsory',
      '/settings',
      '/administrator',
      '/resources',
      '/resources/courses',
      '/contribute',
      '/contribute/add',
      '/leaderboard',
    ]) {
      workingAs.value = presGrant;
      leaveRoleOutside(at);
      expect(workingAs.value, isNull, reason: at);
    }
  });

  test('U-1: Home keeps Open as Student and a contributor or custom role', () {
    addTearDown(() {
      workingAs.value = null;
      viewAs.value = null;
    });
    viewAs.value = ViewAs.student;
    leaveRoleOutside('/');
    expect(viewAs.value, ViewAs.student);
    viewAs.value = null;
    final c = Grant(
      role: GrantRole.contributor,
      email: studentEmail,
      name: 'C',
      campus: 'goa',
      scope: 'all',
      active: true,
      expiresAt: DateTime.now().add(const Duration(days: 100)),
    );
    workingAs.value = c;
    leaveRoleOutside('/');
    expect(workingAs.value, c);
  });
}

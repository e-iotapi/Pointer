// Characterization of the pure helpers split out of grant_form.dart.
import 'package:cgpa_calculator/admin/grant_form_helpers.dart';
import 'package:cgpa_calculator/core/catalog/course_search.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:flutter_test/flutter_test.dart';

RoleDef _custom({String? campus, String? dept}) => RoleDef(
  id: 'r1',
  name: 'Mentor',
  tag: 'MENTOR',
  caps: const {},
  termDays: 90,
  builtin: false,
  campus: campus,
  dept: dept,
);

CourseHit _hit(String id, String title) =>
    CourseHit(id: id, title: title, credits: 3, category: '');

void main() {
  const student = 'f20230802@goa.bits-pilani.ac.in';

  test('grantLabel names the grant it will make', () {
    expect(grantLabel(null, null, 'goa'), 'Grant');
    expect(grantLabel(GrantRole.admin, 'all', 'all'), 'Grant — admin');
    expect(
      grantLabel(GrantRole.dept, 'CS', 'goa', secretary: true),
      'Grant — secretary, CS Goa',
    );
    expect(grantLabel(GrantRole.dept, genDept, 'goa'), 'Grant — electives Goa');
    expect(grantLabel(GrantRole.course, null, 'goa'), 'Grant — course manager');
    expect(
      grantLabel(GrantRole.custom, 'role', 'goa', roleName: 'Mentor'),
      'Grant — Mentor',
    );
  });

  test('GrantTier maps to its grant role', () {
    expect(GrantTier.secretary.role, GrantRole.dept);
    expect(GrantTier.electives.role, GrantRole.dept);
    expect(GrantTier.course.role, GrantRole.course);
    expect(GrantTier.course.label, 'CR');
  });

  test('custom role scope on the pill and in words', () {
    expect(rolePillScope(_custom(campus: 'goa', dept: 'CS')), 'CS');
    expect(rolePillScope(_custom(campus: 'goa', dept: 'all')), 'Goa');
    expect(rolePillScope(_custom()), 'Every campus');
    expect(
      roleScopeText(_custom(campus: 'goa', dept: 'CS')),
      'Computer Science, Goa',
    );
    expect(roleScopeText(_custom()), 'Every department, Every campus');
  });

  test('bareCode and coursePillLabel', () {
    expect(bareCode(' eee f211 '), 'EEEF211');
    expect(
      coursePillLabel(_hit('EEE F211', 'Electrical Machines'), 'eee'),
      'EEE F211',
    );
    expect(
      coursePillLabel(
        _hit('CS F372', 'Operating Systems and Something Long'),
        'operating',
      ),
      'CS F372 · Operating Systems and S…',
    );
  });

  test('grantAddressRefusal', () {
    expect(grantAddressRefusal('', GrantRole.course), isNull);
    expect(grantAddressRefusal(student, null), isNull);
    expect(
      grantAddressRefusal('x@gmail.com', GrantRole.admin),
      'Admins hold a BITS address.',
    );
    expect(
      grantAddressRefusal('prof@goa.bits-pilani.ac.in', GrantRole.admin),
      isNull,
    );
    expect(
      grantAddressRefusal('prof@goa.bits-pilani.ac.in', GrantRole.course),
      startsWith('Refused: this is not a student address.'),
    );
    expect(
      grantAddressRefusal(student, GrantRole.custom, me: student),
      'You cannot give yourself a custom role.',
    );
    expect(
      grantAddressRefusal(
        student,
        GrantRole.custom,
        custom: _custom(campus: 'pilani'),
      ),
      'Mentor is for Pilani; this address is on Goa.',
    );
    expect(
      grantAddressRefusal(
        student,
        GrantRole.custom,
        custom: _custom(campus: 'all'),
      ),
      isNull,
    );
    expect(grantAddressRefusal(student, GrantRole.course), isNull);
  });
}

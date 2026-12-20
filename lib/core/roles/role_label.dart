import 'package:cgpa_calculator/core/roles/roles.dart';

/// "Student", "President · A3", "CR · CS F301".
String roleLabel(Grant? g) => switch (g?.role) {
  null => 'Student',
  GrantRole.admin => 'Admin',
  GrantRole.dept when g!.scope == genDept => 'Electives',
  GrantRole.dept => 'President · ${g!.scopeLabel}',
  GrantRole.course => 'CR · ${g!.scopeLabel}',
  GrantRole.contributor => 'Contributor',
  GrantRole.custom => 'Custom role',
};

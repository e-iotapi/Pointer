import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';

/// The departments on [campus] where I publish links at once.
List<String> linkDepts(String campus) => [
  for (final d in departmentsAt(campus))
    if (publishesDirectly(campus, d) &&
        myRoles.value.may(
          Capability.departmentResources,
          campus: campus,
          scope: d,
        ))
      d,
];

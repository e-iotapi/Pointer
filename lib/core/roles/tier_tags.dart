import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';

/// The tag for [d]: a built-in's own tag (presidents get the light one), a
/// custom role's name in grey.
TierTag tierTagOf(RoleDef d) =>
    d.builtin
        ? TierTag(d.tag, strong: d.id != 'president')
        : TierTag(d.name.toUpperCase(), plain: true);

/// The tag for [g], named by its role in [defs] when that is known.
TierTag tierTagOfGrant(Grant g, RoleDefs defs) {
  final d = switch (g.role) {
    GrantRole.admin => defs['admin'],
    GrantRole.dept => defs['president'],
    GrantRole.course => defs['cr'],
    GrantRole.custom => defs[g.roleId ?? ''],
    GrantRole.contributor => null,
  };
  return d != null
      ? tierTagOf(d)
      : TierTag(g.role.tag, strong: g.role != GrantRole.dept);
}

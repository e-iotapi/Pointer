import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/roles/tier_tags.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/row_group.dart';
import 'package:cgpa_calculator/shared/widgets/scope_chip.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/contrib/contributor_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/sliver_row_group.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cgpa_calculator/admin/views/admin_people_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_people_view_model.g.dart';

/// One grant as a card: tier, scope pills, name and email, and a line.
class GrantTile extends StatelessWidget {
  const GrantTile({
    super.key,
    required this.g,
    this.line,
    this.onTap,
    this.phone,
    this.showPhone = false,
  });
  final Grant g;
  final String? line;
  final VoidCallback? onTap;

  /// The person's staff phone (fix 8), shown when [showPhone] is set.
  final String? phone;
  final bool showPhone;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final now = DateTime.now();
    final left = g.expiresAt.difference(now).inDays;
    final soon = expiresSoon(g);
    final live = g.liveAt(now);
    // A contributor holds until revoked: no end date to show.
    final open = g.role == GrantRole.contributor && live;
    final def =
        g.role == GrantRole.custom
            ? myRoles.value.roleDefs[g.roleId ?? '']
            : null;
    final right = TypeScale.label.copyWith(
      color:
          !live
              ? p.behind
              : soon
              ? p.noticeTone.text
              : p.textMuted,
    );
    return InkWell(
      onTap: onTap,
      child: Container(
        color: soon ? p.noticeTone.fill : null,
        padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // A custom grant goes by its role's name and scope.
                      g.role == GrantRole.dept && g.secretary
                          ? const TierTag('SECRETARY')
                          : tierTagOfGrant(g, myRoles.value.roleDefs),
                      if (def != null) ...[
                        ScopeChip(
                          campusName(def.campus ?? g.campus),
                          icon: Icons.place_outlined,
                        ),
                        ScopeChip(
                          def.dept == null || def.dept == 'all'
                              ? 'Every dept'
                              : def.dept!,
                          muted: true,
                        ),
                      ] else if (g.role != GrantRole.admin) ...[
                        ScopeChip(
                          campusName(g.campus),
                          icon: Icons.place_outlined,
                        ),
                        ScopeChip(g.scopeLabel, muted: true),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // At most a third of the row, wrapping, so large text never
                // pushes it off the edge.
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      open
                          ? ''
                          : !live
                          ? (g.active ? 'EXPIRED' : 'REVOKED')
                          : soon
                          ? 'EXPIRES IN $left DAY${left == 1 ? '' : 'S'}'
                          : shortDay(g.expiresAt, year: true),
                      textAlign: TextAlign.end,
                      style: right,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            NameEmail(g.name, g.email),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    line ??
                        [
                          if (g.role == GrantRole.custom)
                            g.grantedByName.isEmpty
                                ? 'Custom role'
                                : 'Custom role · appointed by '
                                    '${g.grantedByName}'
                          else if (g.grantedByName.isNotEmpty)
                            'Appointed by ${g.grantedByName}',
                          if (!live)
                            'ended'
                          else if (!open)
                            'until ${shortDay(g.expiresAt, year: true)}',
                        ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TypeScale.caption.copyWith(
                      fontSize: 10.5,
                      color: p.textMuted,
                    ),
                  ),
                ),
                if (showPhone && live) ...[
                  const SizedBox(width: 8),
                  // No icon for a number that is not there.
                  if (phone != null) ...[
                    Icon(Icons.call_outlined, size: 12, color: p.textMuted),
                    const SizedBox(width: 4),
                  ],
                  SelectableText(
                    phone ?? 'No phone yet',
                    style: TypeScale.caption.copyWith(
                      fontSize: phone == null ? 10.5 : 11,
                      color: phone == null ? p.textMuted : p.text,
                      fontWeight:
                          phone == null ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
            if (soon) ...[
              const SizedBox(height: 4),
              Text(
                'Renewing is deliberate. Do nothing and the grant lapses on '
                'its own.',
                style: TypeScale.caption.copyWith(
                  fontSize: 10.5,
                  height: 1.4,
                  color: p.noticeTone.text,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A live grant with at most 7 days left (§10.3): drawn amber.
bool expiresSoon(Grant g, [DateTime? now]) {
  final left = g.expiresAt.difference(now ?? DateTime.now()).inDays;
  return g.active && left >= 0 && left <= 7;
}

/// Maintainer grants, ordered admin, president, secretary, CR, custom.
/// Contributors have their own page (Controls › Contributors).
List<Grant> _byRole(List<Grant> all) => [
  for (final g in all)
    if (g.role != GrantRole.contributor) g,
]..sort((a, b) {
  final r = a.role.index.compareTo(b.role.index);
  if (r != 0) return r;
  if (a.secretary != b.secretary) return a.secretary ? 1 : -1;
  // Custom grants sit together under their role's name.
  final byRole = (a.roleId ?? '').compareTo(b.roleId ?? '');
  return byRole != 0 ? byRole : a.name.compareTo(b.name);
});

/// The one department a president or secretary sees People in; null for
/// owners, admins and anyone reaching more than one department.
({String campus, String dept})? peopleScope(MyRoles r) {
  if (r.owner || r.admin) return null;
  final own = {for (final g in r.presidencies) (campus: g.campus, dept: g.scope)};
  return own.length == 1 ? own.single : null;
}

/// Whether [g] belongs to [scope]'s department: its president, secretary,
/// CRs and custom roles scoped there.
bool inPeopleScope(Grant g, ({String campus, String dept}) scope) =>
    g.campus == scope.campus &&
    switch (g.role) {
      GrantRole.dept => g.scope == scope.dept,
      GrantRole.course => deptOf(g.scope) == scope.dept,
      GrantRole.contributor => g.dept == scope.dept,
      GrantRole.custom =>
        myRoles.value.roleDefs[g.roleId ?? '']?.dept == scope.dept,
      GrantRole.admin => false,
    };

/// Board `AdminPeople`: every grant, filtered by campus or expiring soon;
/// tap one for that person's recent edits and the revoke button.
class AdminPeople extends StatefulWidget {
  const AdminPeople({super.key});

  @override
  State<AdminPeople> createState() => _AdminPeopleState();
}

class _AdminPeopleState extends State<AdminPeople> {
  String _filter = 'All';

  /// A president or secretary sees their own department only.
  final _scope = peopleScope(myRoles.value);

  bool _shows(Grant g) => switch (_filter) {
    _ when _scope != null && !inPeopleScope(g, _scope) => false,
    'All' => true,
    'Expiring' => expiresSoon(g),
    _ => campusName(g.campus) == _filter || g.campus == 'all',
  };

  @override
  Widget build(BuildContext context) => Loaded<List<Grant>>(
    cacheKey: 'people-roster',
    load: () async => _byRole(await roleStore!.roster()),
    peek: () => switch (roleStore!.peekRoster()) {
      final all? => _byRole(all),
      _ => null,
    },
    builder: (context, grants, reload) {
      final shown = grants.where(_shows).toList();
      final now = DateTime.now();
      final people =
          {
            for (final g in grants)
              if (g.liveAt(now) && (_scope == null || inPeopleScope(g, _scope)))
                g.email,
          }.length;
      return PageFrame(
        header: AdminPeopleView(
          state: AdminPeopleData(eyebrow: '$people PEOPLE'),
          actions: const AdminPeopleActions(),
        ),
        bottom: BottomAction(
          child: PrimaryButton(
            label: 'Appoint someone',
            icon: Icons.add_rounded,
            onPressed: () async {
              await context.push(Routes.adminGrant);
              reload();
            },
          ),
        ),
        children: [
          ChoicePills<String>(
            values: const [
              'All',
              'Goa',
              'Hyderabad',
              'Pilani',
              'Expiring',
            ],
            selected: _filter,
            label: (v) => v == 'Hyderabad' ? 'Hyd' : v,
            equal: true,
            onSelected: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: Space.md),
          if (shown.isEmpty)
            const Note('Nobody here yet.')
          else
            // Lazy: a campus roster runs to hundreds (docs/topics/05_ui_and_routing.md).
            SliverRowGroup(
              count: shown.length,
              row: (context, i) {
                final g = shown[i];
                return GrantTile(
                  g: g,
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => PersonPage(grant: g)),
                    );
                    reload();
                  },
                );
              },
            ),
          const Note(
            'Names and emails are always shown. Tap anyone to see what they '
            'have changed, and revoke from that same screen — removing '
            'someone does not undo their edits.',
          ),
        ],
      );
    },
  );
}

/// One person's grant, their recent edits from the audit log, and revoke
/// beside them (§4: removal does not undo what they wrote).
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.grant});
  final Grant grant;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  bool _busy = false;
  late Grant _g = widget.grant;

  bool get secretary => _g.role == GrantRole.dept && _g.secretary;

  Future<void> _revoke() async {
    final ok = await confirmDialog(
      context,
      title: 'Revoke ${_g.name}?',
      body:
          'Their ${secretary ? 'department secretary' : _g.role.label.toLowerCase()} access for ${_g.scopeLabel} '
          'ends now. What they changed stays; revert a bad edit separately.',
      action: 'Revoke',
      cancel: 'Keep',
      danger: true,
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      if (_g.role == GrantRole.contributor) {
        await ContributorStore(roleStore!).revoke(_g);
      } else {
        await roleStore!.revoke(_g);
      }
      _g = Grant(
        role: _g.role,
        email: _g.email,
        name: _g.name,
        campus: _g.campus,
        scope: _g.scope,
        programme: _g.programme,
        active: false,
        expiresAt: _g.expiresAt,
        grantedByName: _g.grantedByName,
        secretary: _g.secretary,
        dept: _g.dept,
        roleId: _g.roleId,
      );
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(problem(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = myRoles.value;
    final defs = r.roleDefs;
    // M1: the one appointment check; contributors are approved, not appointed.
    final mayRevoke = switch (_g.role) {
      GrantRole.contributor => r.may(
        Capability.approveContributors,
        campus: _g.campus,
      ),
      GrantRole.custom => switch (defs[_g.roleId ?? '']) {
        final d? => r.mayAppoint(d),
        null => r.owner || r.admin,
      },
      GrantRole.admin => r.mayAppoint(defs['admin']!),
      GrantRole.dept => r.mayAppoint(
        defs['president']!,
        at: Reach(role: 'president', campus: _g.campus, dept: _g.scope),
      ),
      GrantRole.course => r.mayAppoint(
        defs['cr']!,
        at: Reach(
          role: 'cr',
          campus: _g.campus,
          dept: deptOf(_g.scope),
          course: _g.scope,
        ),
      ),
    };
    final revoke = mayRevoke && _g.active;
    // "CR" is an acronym, not a sentence-case word (BUG-51): keep it as is,
    // sentence-case everything else instead of the tag's raw ALL-CAPS form.
    final roleWord =
        secretary
            ? 'Secretary'
            : _g.role == GrantRole.course
            ? 'CR'
            : '${_g.role.tag[0]}${_g.role.tag.substring(1).toLowerCase()}';
    return PageFrame(
      header: PageHeader(
        eyebrow:
            secretary
                ? 'SECRETARY'
                : _g.role == GrantRole.custom
                ? (defs[_g.roleId ?? '']?.name.toUpperCase() ?? 'DELETED ROLE')
                : _g.role.tag,
        title: _g.name,
      ),
      bottom:
          revoke
              ? BottomAction(
                caption:
                    'Revoking deactivates the grant; it is kept, with the '
                    'audit log pointing at it.'
                    // Only a president grant leaves CRs behind (BUG-51).
                    '${_g.role == GrantRole.dept && !_g.secretary ? ' Their CRs stay in place.' : ''}',
                child: PrimaryButton(
                  label: _busy ? 'Revoking…' : 'Revoke $roleWord',
                  onPressed: _busy ? null : _revoke,
                ),
              )
              : null,
      children: [
        RowGroup(children: [GrantTile(g: _g)]),
        const SectionLabel('Recent edits'),
        Loaded<List<AuditEntry>>(
          cacheKey: 'people-recent-edits|${_g.email}',
          load: () => roleStore!.audit(actor: _g.email, limit: 20),
          peek: () => roleStore!.peekAudit(actor: _g.email, limit: 20),
          builder:
              (context, entries, _) =>
                  entries.isEmpty
                      ? const Note('Nothing changed yet.')
                      : AppCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final (i, e) in entries.indexed) ...[
                              if (i > 0) const CardDivider(),
                              CardRow(
                                title: e.summary,
                                titleLines: 2,
                                subtitle: ago(e.at),
                              ),
                            ],
                          ],
                        ),
                      ),
        ),
      ],
    );
  }
}

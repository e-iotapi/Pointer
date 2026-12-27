import 'package:cgpa_calculator/core/roles/tier_tags.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/catalog/publish.dart';
import 'package:cgpa_calculator/core/prefs/prefs_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/role_label.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// What the Controls rows say, read once when the page opens.
typedef _Live =
    ({List<Grant>? grants, PublicContact? contact, int owners, int drafts});

/// "3 presidents", "1 admin".
String _n(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';

/// A grant term in words: "1 semester", "2 years", else days.
String termSpan(int days) {
  if (days % 365 == 0) return _n(days ~/ 365, 'year');
  final sems = (days / 183).round();
  if (sems > 0 && (days - sems * 183).abs() <= 3) return _n(sems, 'semester');
  return _n(days, 'day');
}

/// The Controls tools that reached stable on 20 Dec 2026 are NEW for 30 days,
/// or until the person opens one.
final controlsNewUntil = DateTime(2027, 1, 20);

/// Code-owned in `m_admin_home`: tier and scope on an ink card (§10.2).
/// Under Open as, it names the role being previewed.
class AdminScopeCard extends StatelessWidget {
  const AdminScopeCard({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ViewAs?>(
    valueListenable: viewAs,
    builder: (context, _, _) => _card(context),
  );

  Widget _card(BuildContext context) {
    final p = AppPalette.of(context);
    final r = myRoles.value;
    // Under Open as an owner sees what that role's holder sees.
    final view = r.owner ? viewAs.value : null;
    final lens = view != null && view.role.id != 'student';
    final owner = r.owner && !lens;
    final other = lens && view.role.id != 'admin';
    // Neither owner nor admin: the card names their own grant.
    final own =
        r.owner || r.admin
            ? null
            : r.presidencies.firstOrNull ?? r.courses.firstOrNull ?? r.custom;
    final name = roleStore?.myName ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      decoration: BoxDecoration(
        // Ink in both modes, as the board draws it (N11).
        color: p.navBackground,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          lens
              ? tierTagOf(view.role)
              : own != null
              // Its words only: the CR tag's dark ground would vanish on this card.
              ? TierTag(tierTagOfGrant(own, r.roleDefs).text)
              : TierTag(owner ? 'OWNER' : 'ADMIN'),
          const SizedBox(height: Space.sm),
          Text(
            '${name.isEmpty ? '' : '$name — '}'
            '${other
                ? view.label
                : own != null
                ? roleLabel(own)
                : owner
                ? 'every campus, every department'
                : 'appointments, every campus'}',
            style: TypeScale.body.copyWith(
              color: p.isDark ? p.text : p.onInverse,
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(
            other
                ? 'Open as ${view.role.name}: Controls shows only what '
                    'this role may reach.'
                : own != null
                ? 'Controls shows only what your role may reach.'
                : owner
                ? 'Owners publish, appoint admins and add other owners. Any '
                    'verified Google account can be one — keep at least one '
                    'that survives graduation.'
                : 'Admins appoint presidents and CRs and keep the public '
                    'contact. Publishing and ownership stay with owners.',
            style: TypeScale.caption.copyWith(color: p.navIcon),
          ),
        ],
      ),
    );
  }
}

/// Code-owned in `m_admin_home`: the sections this person can reach, each
/// row with a live subtitle read once when the page opens. Publishing and
/// ownership are owner only (§4).
class AdminHomeTiles extends StatefulWidget {
  const AdminHomeTiles({super.key});

  @override
  State<AdminHomeTiles> createState() => AdminHomeTilesState();
}

class AdminHomeTilesState extends State<AdminHomeTiles> {
  _Live? _live;

  @override
  void initState() {
    super.initState();
    viewAs.addListener(_lens);
    _load();
  }

  // Switching the Open as lens rebuilds the tiles.
  void _lens() => setState(() {});

  @override
  void dispose() {
    viewAs.removeListener(_lens);
    super.dispose();
  }

  /// The grants behind the Maintainers counts. The rules let only
  /// readAuditAndRoster read grants, and a president or CR only their own
  /// campus, so ask no wider than [me] reaches; a refusal leaves the plain
  /// subtitle instead of failing every other read.
  @visibleForTesting
  static Future<List<Grant>?> roster(RoleStore store, MyRoles me) async {
    final reach = me.reach(Capability.readAuditAndRoster);
    if (reach.isEmpty) return null;
    final all = reach.any((x) => x.campus == 'all');
    try {
      return await store.roster(campus: all ? null : reach.first.campus);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final store = roleStore;
    if (store == null) return;
    // Read only what a tile shows to this person: a president, CR or custom
    // holder triggers no read the rules would refuse.
    final me = myRoles.value;
    bool can(Iterable<Capability> caps) =>
        caps.any((c) => me.reach(c).isNotEmpty);
    Future<T?> none<T>() async => null;
    try {
      final r = await Future.wait<Object?>([
        roster(store, me),
        can([Capability.publicContact]) ? store.publicContact() : none(),
        can([Capability.addRemoveOwners]) ? store.owners() : none(),
        can([Capability.publish]) ? CatalogStore(store).drafts() : none(),
      ]);
      if (!mounted) return;
      setState(
        () =>
            _live = (
              grants: r[0] as List<Grant>?,
              contact: r[1] as PublicContact?,
              owners:
                  (r[2] as List<Map<String, dynamic>>? ?? const [])
                      .where((o) => o['active'] == true)
                      .length,
              drafts: (r[3] as List?)?.length ?? 0,
            ),
      );
    } catch (_) {
      // The rows keep their plain subtitles; each page says what failed.
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = myRoles.value;
    // Under Open as an owner sees what that role's holder sees.
    final view = r.owner ? viewAs.value : null;
    final lens = view != null && view.role.id != 'student';
    final owner = r.owner && !lens;
    final me = effectiveRoles;
    // A tile shows when a row behind it reaches somewhere.
    bool can(Iterable<Capability> caps) =>
        caps.any((c) => me.reach(c).isNotEmpty);
    final live = _live;
    void go(String to) => context.push(to);
    final seen = newSeen();
    CountBadge? fresh(String to) =>
        CountBadge.newUntil(controlsNewUntil, seen: seen.contains(to));
    // Opening a tool takes its NEW tag away.
    // [key] is the tile's own route when the tap goes one level deeper.
    void open(String to, [String? key]) {
      final k = key ?? to;
      if (fresh(k) != null) setState(() => markNewSeen(k));
      go(to);
    }

    String? people() {
      final grants = live?.grants;
      if (grants == null) return null;
      final now = DateTime.now();
      int count(GrantRole role) =>
          grants.where((g) => g.role == role && g.liveAt(now)).length;
      final custom = [
        for (final d in r.roleDefs.byId.values)
          if (!d.builtin)
            (
              d.name.toLowerCase(),
              grants
                  .where(
                    (g) =>
                        g.role == GrantRole.custom &&
                        g.roleId == d.id &&
                        g.liveAt(now),
                  )
                  .length,
            ),
      ];
      return [
        _n(count(GrantRole.dept), 'president'),
        _n(count(GrantRole.course), 'course manager'),
        _n(count(GrantRole.admin), 'admin'),
        for (final (name, n) in custom)
          if (n > 0) _n(n, name),
      ].join(' · ');
    }

    // One tap: a single course (or department) with nothing wider opens it.
    String courseTo() {
      if (can([
        for (final c in courseToolsCaps)
          if (!c.courseToolsCourse) c,
      ])) {
        return Routes.adminCourseTools;
      }
      final one = {
        for (final c in courseToolsCourseCaps)
          for (final x in me.reach(c)) (x.campus, x.course),
      };
      if (one.singleOrNull case (final campus, final String course)
          when campus != 'all') {
        return Routes.crCourse(campus, course);
      }
      return Routes.adminCourseTools;
    }

    String reviewsTo() {
      final one = {
        for (final x in me.reach(Capability.moderateReviews)) (x.campus, x.dept),
      };
      if (one.singleOrNull case (final campus, final String dept)
          when campus != 'all' &&
              dept != 'all' &&
              !can(const [Capability.reviewGateSwitch])) {
        return Routes.deptReviews(campus, dept);
      }
      return Routes.adminReviews;
    }

    final handovers = [
      if (!lens)
        for (final g in r.presidencies)
          if (g.scope != genDept && !g.secretary) g,
    ];

    final contact = live?.contact;
    final contactOn =
        contact != null && contact.enabled && contact.target.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (can(appointCaps) ||
            can([Capability.readAuditAndRoster]) ||
            handovers.isNotEmpty) ...[
          const SectionLabel('People'),
          _Rows([
            if (can(appointCaps)) ...[
              _Row(
                Icons.group_outlined,
                'Maintainers',
                people() ?? 'Presidents, course managers and admins',
                () => go(Routes.adminPeople),
              ),
              _Row(
                Icons.add_rounded,
                'Appoint someone',
                // Only owners can appoint an admin (BUG-26): say so accurately.
                owner
                    ? 'A president, CR or admin, for a set term'
                    : 'A president or CR, for a set term',
                () => go(Routes.adminGrant),
                mint: true,
              ),
            ],
            if (can([Capability.readAuditAndRoster]))
              _Row(
                Icons.badge_outlined,
                'Roster',
                'By campus, with volunteers',
                () => go(Routes.adminRoster),
              ),
            for (final g in handovers)
              _Row(
                Icons.swap_horiz_rounded,
                'Hand over to your successor',
                roleLabel(g),
                () => go(Routes.deptSuccession(g.campus, g.scope)),
                titleLines: 2, // long title wraps on 320-wide phones
              ),
          ]),
        ],
        if (can(courseToolsCaps) ||
            can(reviewsCaps) ||
            can(const [Capability.publishTimetable]) ||
            can(const [Capability.approveContributors]) ||
            can(const [Capability.postNotices])) ...[
          const SectionLabel('Tools'),
          _Rows([
            if (can(courseToolsCaps))
              _Row(
                Icons.build_outlined,
                'Course tools',
                'Courses, eval schemes, professors, resources',
                () => open(courseTo(), Routes.adminCourseTools),
                titleBadge: fresh(Routes.adminCourseTools),
              ),
            if (can(reviewsCaps))
              _Row(
                Icons.rate_review_outlined,
                'Reviews',
                'Moderation and compulsory reviews',
                () => open(reviewsTo(), Routes.adminReviews),
                titleBadge: fresh(Routes.adminReviews),
              ),
            if (can(const [Capability.approveContributors]))
              _Row(
                Icons.volunteer_activism_outlined,
                'Contributors',
                'Requests, contributors, their links and activity',
                () => open(Routes.adminContributors),
                titleBadge: fresh(Routes.adminContributors),
              ),
            if (can(const [Capability.publishTimetable]))
              _Row(
                Icons.calendar_month_outlined,
                'Timetable',
                'Upload or edit a campus timetable',
                () => open(Routes.adminTimetable),
                titleBadge: fresh(Routes.adminTimetable),
              ),
            if (can(const [Capability.postNotices]))
              _Row(
                Icons.campaign_outlined,
                'Notices',
                'Post or remove notices for students',
                () => open(Routes.adminNotices),
                titleBadge: fresh(Routes.adminNotices),
              ),
          ]),
        ],
        if (can([
          ...rolesCaps,
          Capability.publicContact,
          Capability.readAuditAndRoster,
        ])) ...[
          const SectionLabel('Owners and admins'),
          _Rows([
            if (can(rolesCaps))
              _Row(
                Icons.shield_outlined,
                'Roles',
                'What each role may do, its scope and term',
                () => open(Routes.adminRoles),
                titleBadge: fresh(Routes.adminRoles),
              ),
            if (can([Capability.publicContact]))
              _Row(
                Icons.chat_bubble_outline_rounded,
                'Public contact',
                contact == null || contact.name.isEmpty
                    ? 'Shown on empty pages'
                    : '${contact.name} · ${contact.method == 'whatsapp' ? 'WhatsApp' : contact.method} · '
                        'shown on empty pages',
                () => go(Routes.adminContact),
                badge:
                    live == null
                        ? null
                        : contactOn
                        ? const CountBadge('ON', tone: CountTone.on)
                        : const CountBadge('OFF', tone: CountTone.neutral),
              ),
            if (can([Capability.readAuditAndRoster]))
              _Row(
                Icons.notes_rounded,
                'Audit log',
                'Append-only · nothing here can be deleted',
                () => go(Routes.adminAudit),
              ),
          ]),
        ],
        if (can([
          Capability.addRemoveOwners,
          Capability.publish,
          Capability.openAs,
        ])) ...[
          const SectionLabel('Owner only'),
          _Rows([
            if (can([Capability.addRemoveOwners]))
              _Row(
                Icons.person_outline_rounded,
                'Owners',
                live == null
                    ? 'You cannot remove yourself'
                    : '${live.owners} active · you cannot remove yourself',
                () => go(Routes.adminOwners),
              ),
            if (can([Capability.publish]))
              _Row(
                Icons.publish_rounded,
                'Publish catalogue',
                live == null
                    ? 'The diff in CGPA terms, then Publish'
                    : live.drafts == 0
                    ? 'Nothing waiting'
                    : '${_n(live.drafts, 'change')} waiting',
                () => go(Routes.adminPublish),
                badge:
                    (live?.drafts ?? 0) > 0
                        ? CountBadge('${live!.drafts}')
                        : null,
              ),
            if (can([Capability.openAs]))
              _Row(
                Icons.visibility_outlined,
                'Open Pointer as',
                'See the app as any role; saves stay yours',
                () => go(Routes.openAs),
              ),
            if (can([Capability.publish]))
              _Row(
                Icons.insights_outlined,
                'Site analytics',
                'Users, daily actives and the busiest hours',
                () => go(Routes.adminAnalytics),
              ),
          ]),
        ],
      ],
    );
  }
}

/// One Controls row: a 32 px tile, the title over a live subtitle, and a
/// badge or chevron. No [onTap] draws it disabled.
class _Row {
  const _Row(
    this.icon,
    this.title,
    this.subtitle,
    this.onTap, {
    this.mint = false,
    this.badge,
    this.titleBadge,
    this.titleLines = 1,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  final bool mint;
  final Widget? badge;
  final Widget? titleBadge;
  final int titleLines;
}

class _Rows extends StatelessWidget {
  const _Rows(this.rows);
  final List<_Row> rows;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const CardDivider(),
            Opacity(
              opacity: r.onTap == null ? 0.55 : 1,
              child: CardRow(
                minHeight: 56,
                leading: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: r.mint ? p.hero : p.surfaceSunken,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    r.icon,
                    size: 17,
                    color: r.mint ? p.onHero : p.icon,
                  ),
                ),
                title: r.title,
                titleLines: r.titleLines,
                titleBadge: r.titleBadge,
                subtitle: r.subtitle,
                trailing:
                    r.badge == null
                        ? null
                        : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            r.badge!,
                            Icon(
                              Icons.chevron_right_rounded,
                              color: p.textMuted,
                            ),
                          ],
                        ),
                onTap: r.onTap,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:cgpa_calculator/admin/leaderboard_name.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/roles/tier_tags.dart';
import 'package:cgpa_calculator/shared/widgets/tier_tag.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/analytics/analytics_store.dart';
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
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// What the Controls rows say, read once when the page opens.
typedef _Live =
    ({
      List<Grant> grants,
      PublicContact? contact,
      int owners,
      int drafts,
    });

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

/// Board `AdminHome` (§10.2): tier and scope on an ink card, then the
/// sections this person can reach, each row with a live subtitle.
/// Publishing and ownership are owner only (§4).
class AdminHome extends StatefulWidget {
  const AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  _Live? _live;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = roleStore;
    if (store == null) return;
    try {
      final r = await Future.wait<Object?>([
        store.roster(),
        store.publicContact(),
        store.owners(),
        CatalogStore(store).drafts(),
      ]);
      if (!mounted) return;
      setState(
        () =>
            _live = (
              grants: r[0] as List<Grant>,
              contact: r[1] as PublicContact?,
              owners:
                  (r[2] as List<Map<String, dynamic>>)
                      .where((o) => o['active'] == true)
                      .length,
              drafts: (r[3] as List).length,
            ),
      );
    } catch (_) {
      // The rows keep their plain subtitles; each page says what failed.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final r = myRoles.value;
    // Under Open as an owner sees what that role's holder sees.
    final view = r.owner ? viewAs.value : null;
    final lens = view != null && view.role.id != 'student';
    final owner = r.owner && !lens;
    final other = lens && view.role.id != 'admin';
    final me = lens ? view.roles : r;
    // Neither owner nor admin: the card names their own grant.
    final own =
        r.owner || r.admin
            ? null
            : r.presidencies.firstOrNull ?? r.courses.firstOrNull ?? r.custom;
    // A tile shows when a row behind it reaches somewhere.
    bool can(Iterable<Capability> caps) =>
        caps.any((c) => me.reach(c).isNotEmpty);
    final name = roleStore?.myName ?? '';
    final live = _live;
    void go(String to) => context.push(to);
    final seen = newSeen();
    CountBadge? fresh(String to) =>
        CountBadge.newUntil(controlsNewUntil, seen: seen.contains(to));
    // Opening a tool takes its NEW tag away.
    void open(String to) {
      if (fresh(to) != null) setState(() => markNewSeen(to));
      go(to);
    }

    String? people() {
      if (live == null) return null;
      final now = DateTime.now();
      int count(GrantRole role) =>
          live.grants.where((g) => g.role == role && g.liveAt(now)).length;
      final custom = [
        for (final d in r.roleDefs.byId.values)
          if (!d.builtin)
            (
              d.name.toLowerCase(),
              live.grants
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

    final contact = live?.contact;
    final contactOn =
        contact != null && contact.enabled && contact.target.isNotEmpty;

    return PageFrame(
      header: const ManagerHomeHeader(
        eyebrow: 'POINTER · ADMIN',
        title: 'Controls',
      ),
      children: [
        Container(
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
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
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
                style: TypeScale.caption.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                  color: p.navIcon,
                ),
              ),
            ],
          ),
        ),
        const LeaderboardNameCard(),
        if (can(appointCaps) || can([Capability.readAuditAndRoster])) ...[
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
        ]),
        ],
        if (can(courseToolsCaps) || can(reviewsCaps) || can(const [Capability.publishTimetable]) || can(const [Capability.approveContributors])) ...[
        const SectionLabel('Tools'),
        _Rows([
          if (can(courseToolsCaps))
          _Row(
            Icons.build_outlined,
            'Course tools',
            'Courses, eval schemes, professors, resources',
            () => open(Routes.adminCourseTools),
            titleBadge: fresh(Routes.adminCourseTools),
          ),
          if (can(reviewsCaps))
          _Row(
            Icons.rate_review_outlined,
            'Reviews',
            'Moderation and compulsory reviews',
            () => open(Routes.adminReviews),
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
        ]),
        ],
        if (can([
          Capability.manageRoles,
          Capability.grantTermsCrPresident,
          Capability.grantTermsAdmin,
          Capability.publicContact,
          Capability.readAuditAndRoster,
        ])) ...[
        const SectionLabel('Owners and admins'),
        _Rows([
          if (can([
            Capability.manageRoles,
            Capability.grantTermsCrPresident,
            Capability.grantTermsAdmin,
          ]))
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
        const Note(
          'Grant terms moved into Roles: each role carries its own term. '
          'Merge professors is inside Course tools; '
          'Compulsory reviews is inside Reviews.',
        ),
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
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  final bool mint;
  final Widget? badge;
  final Widget? titleBadge;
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

/// "1,240".
String _thousands(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Owners only (§4, "Publishing, analytics"): Controls' structure over the
/// sampled day docs and exact people counts (docs/topics/04_quota_and_perf.md). Rows of
/// numbers, no charts; about 40 reads an open.
class SiteAnalytics extends StatefulWidget {
  const SiteAnalytics({super.key, this.now});

  /// Fixed in render tests, so the dates do not move daily.
  final DateTime? now;

  @override
  State<SiteAnalytics> createState() => _SiteAnalyticsState();
}

class _SiteAnalyticsState extends State<SiteAnalytics> {
  String? _campus;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final store = AnalyticsStore(roleStore!.db);
    return Loaded<(PeopleCounts, List<DayCounts>)>(
      cacheKey: 'admin-home|$_campus',
      key: ValueKey(_campus),
      load: () async {
        final r = await Future.wait<Object>([
          store.counts(campus: _campus, now: widget.now),
          store.days(30, campus: _campus, now: widget.now),
        ]);
        return (r[0] as PeopleCounts, r[1] as List<DayCounts>);
      },
      peek: () {
        final counts = store.peekCounts(campus: _campus);
        final days = store.peekDays(30, campus: _campus);
        return counts == null || days == null ? null : (counts, days);
      },
      builder: (context, data, _) {
        final (people, days) = data;
        final today = days.first;
        final peakDay = days.fold<DayCounts?>(
          null,
          (b, d) => d.dau > 0 && (b == null || d.dau > b.dau) ? d : b,
        );
        Widget rows(List<Widget> children) => AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, c) in children.indexed) ...[
                if (i > 0) const CardDivider(),
                c,
              ],
            ],
          ),
        );
        CardRow row(
          String title,
          String value, {
          String? subtitle,
          bool peak = false,
        }) => CardRow(
          title: title,
          subtitle: subtitle,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (peak) ...[
                const CountBadge('PEAK', tone: CountTone.on),
                const SizedBox(width: Space.xs),
              ],
              Text(
                value,
                style: TypeScale.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
        String day(String d) {
          final t = DateTime.parse(d);
          const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
          const m = [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec',
          ];
          return '${w[t.weekday - 1]} ${t.day} ${m[t.month - 1]}';
        }

        final hours =
            today.hours.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key));
        return PageFrame(
          header: const PageHeader(
            eyebrow: 'OWNERS ONLY',
            title: 'Site analytics',
          ),
          children: [
            ChoicePills<String?>(
              values: const [null, ...campuses],
              selected: _campus,
              label: (c) => c == null ? 'All campuses' : campusName(c),
              onSelected: (c) => setState(() => _campus = c),
            ),
            const SizedBox(height: Space.sm),
            Container(
              padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
              decoration: BoxDecoration(
                color: p.navBackground,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TierTag('TODAY'),
                  const SizedBox(height: Space.sm),
                  Text(
                    'About ${_thousands(today.dau)} active · '
                    '${_thousands(people.users)} users · '
                    '${_thousands(people.newToday)} new',
                    style: TypeScale.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.isDark ? p.text : p.onInverse,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    today.peak == null
                        ? 'No sampled activity yet today.'
                        : 'Busiest so far ${today.peak!.key}:00, '
                            'about ${_thousands(today.peak!.value)} opens.',
                    style: TypeScale.caption.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                      color: p.navIcon,
                    ),
                  ),
                ],
              ),
            ),
            const SectionLabel('Users'),
            rows([
              row('Signed up', _thousands(people.users)),
              row('New this week', _thousands(people.newWeek)),
              row(
                'Active this week',
                _thousands(people.week),
                subtitle: 'Seen in the last 7 days, give or take a week',
              ),
              row('Active this month', _thousands(people.month)),
            ]),
            const SectionLabel('Daily actives, last 30 days'),
            rows([
              for (final d in days)
                row(day(d.day), _thousands(d.dau), peak: d == peakDay),
            ]),
            if (hours.isNotEmpty) ...[
              const SectionLabel('Today by hour'),
              rows([
                for (final h in hours)
                  row(
                    '${h.key}:00',
                    _thousands(h.value),
                    peak: h.key == today.peak?.key,
                  ),
              ]),
            ],
            const SizedBox(height: Space.sm),
            const Notice(
              text: TextSpan(
                text:
                    'Active counts are estimates from 1 in 20 people a day, '
                    'in India time. User counts are exact.',
              ),
            ),
          ],
        );
      },
    );
  }
}

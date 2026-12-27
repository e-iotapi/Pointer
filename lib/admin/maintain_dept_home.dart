part of 'maintain.dart';

/// Board `DeptHome`: a president's department on their campus.
class DeptHome extends StatelessWidget {
  const DeptHome({
    super.key,
    required this.campus,
    required this.dept,
    this.hideReviews = false,
  });
  final String campus, dept;

  /// Opened from Controls › Course tools: Reviews has its own tile there.
  final bool hideReviews;

  /// The key [DeptHome] is cached under, for [prefetchDeptScreens].
  static String cacheKey(String campus, String dept) =>
      'dept-home|$campus|$dept';

  /// Every count on the board, read at once rather than one after another
  /// (TM-16: six round trips in a row kept the board blank 2-6 s).
  static Future<DeptHomeData> load(String campus, String dept) async {
    final courses = deptCourses(dept);
    final (links, rawFlags, reported, profs, offerings, audit) =
        await (
          _maybe(resourceStore?.department(campus, dept)),
          _maybe(resourceStore?.flags(campus, dept)),
          _maybe(
            reviewStore?.moderation(
              campus,
              dept,
              hidden: false,
              reportedOnly: true,
            ),
          ),
          _maybe(
            ProfessorStore(
              roleStore!.db,
              roles: roleStore,
            ).department(campus, dept),
          ),
          _store.offerings(courses.map((c) => c.id), campus, maintainedTerm),
          _maybe(roleStore!.audit(campus: campus, limit: 200)),
        ).wait;
    // A report can outlive its link; only count ones still listed (BUG-13).
    final liveIds = {for (final r in links ?? const []) r.id};
    final flags = [
      for (final f in rawFlags ?? const [])
        if (liveIds.contains(f.resourceId)) f,
    ];
    return (
      offerings: offerings,
      links: links == null ? null : departmentList(links).length,
      flagged: flags.length,
      reported: reported?.length,
      profs: profs?.where((x) => !x.removed).length,
      audit: audit,
    );
  }

  /// [load] from the saved copies. The offerings must be saved; the counts
  /// that are live reads (reports) show once [load] lands.
  static DeptHomeData? peek(String campus, String dept) {
    final offerings = _store.peekOfferings(
      deptCourses(dept).map((c) => c.id),
      campus,
      maintainedTerm,
    );
    if (offerings == null) return null;
    final links = resourceStore?.peekDepartment(campus, dept);
    final profs = ProfessorStore(
      roleStore!.db,
      roles: roleStore,
    ).peekDepartment(campus, dept);
    return (
      offerings: offerings,
      links: links == null ? null : departmentList(links).length,
      flagged: null,
      reported: null,
      profs: profs?.where((x) => !x.removed).length,
      audit: roleStore!.peekAudit(campus: campus, limit: 200),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final courses = deptCourses(dept);
    final ids = {for (final c in courses) c.id};
    // Display: the programme the president was appointed for.
    final mine =
        myRoles.value.presidencies
            .where((g) => g.campus == campus && g.scope == dept)
            .firstOrNull
            ?.programme;
    final others = [
      for (final x in departments[dept]?.programmes ?? const <String>[])
        if (x != mine) x,
    ];
    final shared =
        others.isEmpty || (mine == null && others.length < 2)
            ? ''
            : '. You share it, as equals, with the ${others.join(', ')} '
                'president${others.length == 1 ? '' : 's'}';
    return Loaded<DeptHomeData>(
      cacheKey: cacheKey(campus, dept),
      load: () => load(campus, dept),
      peek: () => peek(campus, dept),
      gated: (context, d, reload, saved) {
        final missing =
            courses
                .where((c) => !(d.offerings[c.id]?.hasScheme ?? false))
                .length;
        Widget badge(int? n) =>
            n == null || n == 0 ? const SizedBox.shrink() : CountBadge('$n');
        String plural(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

        // Each row shows only when its own rows of the table reach here.
        bool can(List<Capability> caps) => caps.any(
          (c) => effectiveRoles.may(c, campus: campus, scope: dept),
        );
        final rows = [
          if (can(const [
            Capability.courseStructures,
            Capability.bulkUpload,
            Capability.degreeRequirements,
          ]))
          CardRow(
            leading: IconTile(Icons.account_tree_outlined),
            title: 'Course structures',
            titleLines: 2,
            subtitle:
                '${plural(courses.length, 'course')}'
                '${missing == 0 ? '' : ' · $missing without a scheme'}',
            trailing: badge(missing),
            minHeight: 58,
            onTap: () async {
              await context.push(Routes.deptCourses(campus, dept));
              reload();
            },
          ),
          if (can(const [Capability.departmentResources]))
          CardRow(
            leading: IconTile(Icons.link_rounded),
            title: 'Resources',
            subtitle:
                d.links == null
                    ? 'Department and course links'
                    : '${plural(d.links!, 'link')}'
                        '${(d.flagged ?? 0) == 0 ? '' : ' · ${d.flagged} reported'}',
            trailing: badge(d.flagged),
            minHeight: 58,
            onTap: () async {
              await context.push(Routes.deptResources(campus, dept));
              reload();
            },
          ),
          if (!hideReviews && can(const [Capability.moderateReviews]))
            CardRow(
              leading: IconTile(Icons.rate_review_outlined),
              title: 'Reviews',
              // The reports are live: nothing is claimed from a saved copy.
              subtitle:
                  saved
                      ? null
                      : d.reported == null || d.reported == 0
                      ? 'Nothing reported'
                      : '${plural(d.reported!, 'review')} reported',
              trailing: badge(d.reported),
              minHeight: 58,
              onTap: () async {
                await context.push(Routes.deptReviews(campus, dept));
                reload();
              },
            ),
          if (can(const [Capability.professors, Capability.mergeProfessors]))
          CardRow(
            leading: IconTile(Icons.school_outlined),
            title: 'Professors',
            subtitle:
                d.profs == null
                    ? 'Add, rename, merge duplicates'
                    : '${plural(d.profs!, 'professor')} · add, rename, merge',
            minHeight: 58,
            onTap: () => context.push(Routes.deptProfessors(campus, dept)),
          ),
          if (can(const [Capability.readAuditAndRoster]))
          CardRow(
            leading: IconTile(Icons.badge_outlined),
            title: 'People',
            subtitle: 'Presidents and CRs on your campus',
            minHeight: 58,
            onTap: () => context.push(Routes.adminRoster),
          ),
          if (can(const [Capability.approveContributors]))
            CardRow(
              leading: IconTile(Icons.volunteer_activism_outlined),
              title: 'Contributors',
              subtitle: 'Requests, contributors, their links and activity',
              minHeight: 58,
              onTap: () => context.push(Routes.adminContributors),
            ),
        ];

        final me = roleStore!.me;
        final week = DateTime.now().subtract(const Duration(days: 7));
        final recent = [
          for (final e in d.audit ?? const <AuditEntry>[])
            if ((e.at?.isAfter(week) ?? false) &&
                (e.actorEmail == me || ids.contains(e.course)))
              e,
        ];
        final byMe = recent.where((e) => e.actorEmail == me).length;
        final byPres =
            recent
                .where((e) => e.actorEmail != me && e.actorRole == 'dept')
                .length;
        final byCrs = recent.where((e) => e.actorRole == 'course').length;

        return PageFrame(
          header: const PageHeader(
            eyebrow: 'DEPARTMENT PRESIDENT',
            title: 'Your department',
            leading: false,
          ),
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ScopeChip(campusName(campus), icon: Icons.place_outlined),
                ScopeChip(_scopeLabel(campus, dept), muted: true),
                ScopeChip(termLabel(maintainedTerm), muted: true),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(
              'Everything below is ${campusName(campus)} '
              '${departmentName(dept).toLowerCase()}'
              '$shared. '
              'The audit log says who changed what.',
              style: TypeScale.caption.copyWith(
                height: 1.45,
                color: p.textMuted,
              ),
            ),
            const SizedBox(height: Space.md),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, r) in rows.indexed) ...[
                    if (i > 0) const CardDivider(),
                    r,
                  ],
                ],
              ),
            ),
            const LeaderboardNameCard(),
            // A secretary never hands over, nor does Electives (B2). Handing
            // over is the president's own grant, not a row of the table.
            if (dept != genDept &&
                !myRoles.value.presidencies.any(
                  (g) => g.campus == campus && g.scope == dept && g.secretary,
                )) ...[
              const SizedBox(height: Space.sm),
              AppCard(
                padding: EdgeInsets.zero,
                child: CardRow(
                  leading: IconTile(Icons.swap_horiz_rounded, amber: true),
                  title: 'Hand over to your successor',
                  titleLines: 2,
                  subtitle: 'They start now · you keep access for 20 days',
                  minHeight: 58,
                  onTap:
                      () => context.push(Routes.deptSuccession(campus, dept)),
                ),
              ),
            ],
            const SizedBox(height: Space.sm),
            InkCard(
              eyebrow: 'THIS WEEK',
              children: [
                Text(
                  '$byMe by you · $byPres by other presidents · '
                  '$byCrs by CRs',
                  style: TypeScale.body.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: p.isDark ? p.text : p.onInverse,
                  ),
                ),
                const SizedBox(height: Space.xs),
                InkWell(
                  onTap: () => context.push(Routes.adminAudit),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Audit log',
                          style: TypeScale.body.copyWith(
                            fontWeight: FontWeight.w700,
                            color: p.hero,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: p.hero,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

part of 'maintain.dart';

/// Board `DeptCourses`: the department's courses this term, each opening the
/// eval structure editor, and the JSON bulk upload (§13.2).
class DeptCourses extends StatefulWidget {
  const DeptCourses({super.key, required this.campus, required this.dept});
  final String campus, dept;

  /// The key the course list is cached under, for [prefetchDeptScreens].
  static String cacheKey(String campus, String dept) =>
      'dept-courses|$campus|$dept';

  /// This term's offerings, each course's CR and the department's claims.
  static Future<DeptCoursesData> load(String campus, String dept) async {
    final claims =
        await _maybe(ClaimStore(roleStore!).claims(campus)) ?? const {};
    final (offerings, grants) =
        await (
          _store.offerings(
            managedCourses(dept, claims).map((c) => c.id),
            campus,
            maintainedTerm,
          ),
          _maybe(roleStore!.roster(campus: campus)),
        ).wait;
    return (
      offerings,
      {
        for (final g in grants ?? const <Grant>[])
          if (g.active && g.role == GrantRole.course) g.scope: g.email,
      },
      claims,
    );
  }

  /// [load] from the saved copies; null if any part is not saved.
  static DeptCoursesData? peek(String campus, String dept) {
    final claims = ClaimStore(roleStore!).peekClaims(campus);
    final grants = roleStore!.peekRoster(campus: campus);
    if (claims == null || grants == null) return null;
    final offerings = _store.peekOfferings(
      managedCourses(dept, claims).map((c) => c.id),
      campus,
      maintainedTerm,
    );
    if (offerings == null) return null;
    return (
      offerings,
      {
        for (final g in grants)
          if (g.active && g.role == GrantRole.course) g.scope: g.email,
      },
      claims,
    );
  }

  @override
  State<DeptCourses> createState() => _DeptCoursesState();
}

class _DeptCoursesState extends State<DeptCourses> {
  final _search = TextEditingController();

  /// The list follows the search after a pause in typing (docs/topics/05_ui_and_routing.md).
  final _typed = Debouncer();
  bool _missingOnly = false;
  int _loads = 0;

  @override
  void dispose() {
    _typed.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _claim(Mastercourselist c, VoidCallback reload) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (_) => IconDialog(
            icon: Icons.open_in_full_rounded,
            title: 'Claim ${c.id} for ${widget.dept}?',
            body:
                'After you claim it, Electives can no longer manage its '
                'resources and ${widget.dept} can.',
            primary: 'Claim course',
            secondary: 'Cancel',
          ),
    );
    if (ok != true || !mounted) return;
    try {
      await ClaimStore(roleStore!).claim(widget.campus, c.id, widget.dept);
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(problem(e))));
      }
      return;
    }
    reload();
  }

  Future<void> _upload(String? source) async {
    if (source == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BulkUploadPage(campus: widget.campus, source: source),
      ),
    );
    setState(() => _loads++);
  }

  Future<void> _paste() async =>
      _upload(await pasteJson(context, '{"schema":"pointer.eval.v1", …}'));

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Loaded<DeptCoursesData>(
      key: ValueKey(_loads),
      cacheKey: DeptCourses.cacheKey(widget.campus, widget.dept),
      load: () => DeptCourses.load(widget.campus, widget.dept),
      peek: () => DeptCourses.peek(widget.campus, widget.dept),
      builder: (context, data, reload) {
        final (offerings, crs, claims) = data;
        final courses = managedCourses(widget.dept, claims);
        final q = _search.text.trim();
        final phrases = queryPhrases(q);
        bool matches(Mastercourselist c) =>
            q.isEmpty ||
            phrases.any((ph) => textMatches(ph, '${c.id} ${c.title}'));
        final shown = [
          for (final c in courses)
            if (matches(c) &&
                (!_missingOnly || !(offerings[c.id]?.hasScheme ?? false)))
              c,
        ];
        // Never a secretary (B2); the row itself says who else may.
        final canClaim =
            myRoles.value.may(
              Capability.claimElectives,
              campus: widget.campus,
              scope: widget.dept,
            ) &&
            !myRoles.value.presidencies.any(
              (g) =>
                  g.campus == widget.campus &&
                  g.scope == widget.dept &&
                  g.secretary,
            );
        final claimable = [
          if (canClaim)
            for (final c in claimableCourses(widget.dept, claims))
              if (matches(c)) c,
        ];
        return PageFrame(
          header: PageHeader(
            eyebrow:
                '${campusName(widget.campus).toUpperCase()} · '
                '${_scopeLabel(widget.campus, widget.dept)} · '
                '${termLabel(maintainedTerm).toUpperCase()}',
            title: 'Course structures',
          ),
          children: [
            DropZone(
              onFile:
                  () async =>
                      _upload(await pickTextFile('.json,application/json')),
              onPaste: _paste,
            ),
            const SizedBox(height: Space.sm),
            const UploadCard(),
            const SizedBox(height: Space.md),
            SearchBox(
              controller: _search,
              hint: 'Search ${courses.length} courses',
              onChanged:
                  (_) => _typed(() {
                    if (mounted) setState(() {});
                  }),
              trailing: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: TextLink(
                  _missingOnly ? 'All' : 'No scheme',
                  onTap: () => setState(() => _missingOnly = !_missingOnly),
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            // Lazy: a department has up to ~130 courses (docs/topics/05_ui_and_routing.md).
            if (shown.isNotEmpty)
              SliverRowGroup(
                count: shown.length,
                inset: 13,
                row: (context, i) {
                  final c = shown[i];
                  return _CourseRow(
                    title: '${c.id} · ${c.title}',
                    o: offerings[c.id],
                    cr: crs[c.id],
                    claimed: claims.containsKey(c.id),
                    onTap: () async {
                      final existing = await freshOffering(
                        c.id,
                        widget.campus,
                        offerings[c.id],
                      );
                      if (!context.mounted) return;
                      final saved = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder:
                              (_) => AdminSchemeEditorPage(
                                courseId: c.id,
                                campus: widget.campus,
                                term: maintainedTerm,
                                existing: existing,
                              ),
                        ),
                      );
                      if (saved == true) reload();
                    },
                  );
                },
              ),
            if (shown.isEmpty && claimable.isEmpty)
              const Note('No course matches.'),
            if (claimable.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              const SectionLabel('Core courses the Electives department holds'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, c) in claimable.indexed) ...[
                      if (i > 0) const CardDivider(),
                      _ClaimRow(
                        title: '${c.id} · ${c.title}',
                        onClaim: () => _claim(c, reload),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: Space.sm),
            Text(
              'You are editing this term\'s offering. Course titles, codes '
              'and credits belong to the catalogue and are not editable here.',
              style: TypeScale.caption.copyWith(
                height: 1.45,
                color: p.textMuted,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One course: code and title, then 20 tall chips for its scheme and CR.
class _CourseRow extends StatelessWidget {
  const _CourseRow({
    required this.title,
    required this.o,
    required this.cr,
    required this.onTap,
    this.claimed = false,
  });
  final String title;
  final Offering? o;
  final String? cr;
  final bool claimed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final o = this.o;
    final chips = <Widget>[];
    if (o == null || !o.hasScheme) {
      chips.add(const MiniChip('No scheme yet', dashed: true));
    } else {
      final n = o.components.length;
      final sum = o.components.fold(0.0, (s, c) => s + c.weight);
      final full = o.weighted ? sum >= 100 : sum >= o.totalMarks;
      chips.add(
        MiniChip(
          '$n component${n == 1 ? '' : 's'}',
          fill: p.hero,
          ink: p.onHero,
        ),
      );
      chips.add(
        MiniChip(
          o.weighted
              ? '${_n(sum)}% assigned'
              : '${_n(sum)} of ${_n(o.totalMarks)} marks',
          fill: full ? null : p.noticeTone.fill,
          ink: full ? null : p.noticeTone.text,
        ),
      );
    }
    if (claimed) chips.add(const MiniChip('Claimed from Electives'));
    chips.add(
      cr == null
          ? const MiniChip('No CR', dashed: true)
          : MiniChip('CR: ${shortEmail(cr!)}', ink: p.text),
    );
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TypeScale.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(spacing: 5, runSpacing: 5, children: chips),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A GEN-prefix core course the president may claim.
class _ClaimRow extends StatelessWidget {
  const _ClaimRow({required this.title, required this.onClaim});
  final String title;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 58),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(15, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TypeScale.body.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: Space.sm),
          PillButton(label: 'Claim', onPressed: onClaim),
        ],
      ),
    ),
  );
}

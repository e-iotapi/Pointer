part of 'professors.dart';

/// Board `ProfessorMerge`: pick the one to keep; the other becomes an alias
/// pointing at it (§16.3 fix 7). No unmerge.
class ProfessorMerge extends StatefulWidget {
  const ProfessorMerge({super.key, this.campus, this.dept});

  /// Null opens with a campus and department to choose (owners, admins).
  final String? campus, dept;

  @override
  State<ProfessorMerge> createState() => _ProfessorMergeState();
}

class _ProfessorMergeState extends State<ProfessorMerge> {
  /// Where I may merge: the first place with a narrower reach, if any.
  late final _reach = myRoles.value.reach(Capability.mergeProfessors);
  late final _narrow = _reach.where((x) => x.campus != 'all').firstOrNull;
  late String _campus =
      widget.campus ??
      _narrow?.campus ??
      campusOfAddress(roleStore!.me) ??
      'goa';
  late final String? _fixedDept =
      widget.dept ?? (_narrow?.dept == 'all' ? null : _narrow?.dept);
  late String? _dept = _fixedDept;

  /// The row picked from the shared department list; its label.
  Branch? _branch;
  String? _keep, _gone;
  bool _busy = false;
  int _loads = 0;

  Future<void> _pickDept() async {
    final v = await showModalBottomSheet<Branch>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => DeptSheet(
            campus: _campus,
            selected: _branch,
            gen: _reach.any((x) => x.dept == null || x.dept == 'all'),
          ),
    );
    if (v == null || !mounted) return;
    setState(() {
      // Professors are listed per department: every ELEC branch shares one.
      _branch = v;
      _dept = v.dept;
      _keep = _gone = null;
    });
  }

  Future<void> _merge(Professor keep, Professor gone) async {
    setState(() => _busy = true);
    try {
      await _store.merge(keep, gone);
      setState(() {
        _keep = _gone = null;
        _loads++;
      });
      if (mounted) _say(context, 'Merged into ${keep.name}.');
    } catch (e) {
      if (mounted) _say(context, problem(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  PageFrame _frame(List<Widget> children, {Widget? bottom}) {
    // Only owners reach every campus (Decision 11), so only they pick one.
    final pickCampus =
        _reach.any((x) => x.campus == 'all') && widget.campus == null;
    final dept = _dept;
    return PageFrame(
      header: const PageHeader(
        eyebrow: 'OWNERS, ADMINS, PRESIDENTS',
        title: 'Merge duplicates',
      ),
      bottom: bottom,
      children: [
        if (pickCampus) ...[
          ChoicePills<String>(
            values: const ['goa', 'hyderabad', 'pilani'],
            selected: _campus,
            label: campusName,
            onSelected:
                (c) => setState(() {
                  _campus = c;
                  _keep = _gone = null;
                }),
          ),
          const SizedBox(height: Space.sm),
        ],
        // A whole-campus reach (an owner, an admin, a campus-wide custom
        // role) picks the department; a president's is fixed.
        if (_fixedDept == null) ...[
          SelectRow(
            text:
                dept == null
                    ? 'Department'
                    : '${branchName(_branch ?? (dept: dept, programme: null))} · '
                        '${branchCodes(_branch ?? (dept: dept, programme: null))}',
            placeholder: dept == null,
            onTap: _pickDept,
          ),
          const SizedBox(height: Space.md),
        ] else if (dept != null) ...[
          ScopePills(campus: _campus, scope: dept),
          const SizedBox(height: Space.sm),
        ],
        ...children,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final caption = TypeScale.caption.copyWith(
      height: 1.45,
      color: p.textMuted,
    );
    final dept = _dept;
    if (dept == null) return _frame(const [Note('Pick a department.')]);
    return Loaded<
      (List<Professor>, Map<String, (int, int)>, List<DuplicatePair>)
    >(
      key: ValueKey('$_campus|$dept|$_loads'),
      load: () async {
        final profs = [
          for (final x in await _store.department(_campus, dept))
            if (!x.removed) x,
        ];
        final (countEntries, dups) =
            await (
              Future.wait([
                for (final x in profs)
                  _store
                      .taught(x, _campus)
                      .then(
                        (t) => MapEntry(x.id, (
                          t.length,
                          t.values.fold(0, (a, l) => a + l.length),
                        )),
                      ),
              ]),
              duplicateSource.possible(_campus, dept, profs),
            ).wait;
        return (profs, Map<String, (int, int)>.fromEntries(countEntries), dups);
      },
      peek: () {
        final saved = _store.peekDepartment(_campus, dept);
        if (saved == null || duplicateSource is! NameDuplicates) return null;
        final profs = [
          for (final x in saved)
            if (!x.removed) x,
        ];
        final counts = <String, (int, int)>{};
        for (final x in profs) {
          final t = _store.peekTaught(x, _campus);
          if (t == null) return null;
          counts[x.id] = (t.length, t.values.fold(0, (a, l) => a + l.length));
        }
        return (profs, counts, likelyPairs(profs));
      },
      builder: (context, data, _) {
        final (profs, counts, dups) = data;
        final keep = profs.where((x) => x.id == _keep).firstOrNull;
        final gone = profs.where((x) => x.id == _gone).firstOrNull;
        String offerings(int n) => '$n offering${n == 1 ? '' : 's'}';
        Widget pick(Professor x) {
          final isKeep = x.id == _keep, isGone = x.id == _gone;
          final (courses, runs) = counts[x.id] ?? (0, 0);
          return CardRow(
            leading: Icon(
              isKeep || isGone
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isKeep || isGone ? p.text : p.textMuted,
            ),
            title: x.name,
            titleLines: 2,
            subtitle:
                '$courses course${courses == 1 ? '' : 's'} · '
                '${offerings(runs)}',
            trailing:
                isKeep
                    ? const TierTag('KEEP', strong: true)
                    : isGone
                    ? const TierTag('MERGE')
                    : const SizedBox.shrink(),
            onTap:
                () => setState(() {
                  if (_keep == null || isKeep) {
                    _keep = isKeep ? null : x.id;
                    if (isKeep) _gone = null;
                  } else {
                    _gone = isGone ? null : x.id;
                  }
                }),
          );
        }

        final runs =
            keep == null || gone == null
                ? 0
                : counts[keep.id]!.$2 + counts[gone.id]!.$2;
        return _frame(
          [
            Text(
              'Two entries for one person split their reviews. Tap the one '
              'to keep, then the one to merge into it.',
              style: caption,
            ),
            const SizedBox(height: Space.sm),
            if (dups.isNotEmpty) ...[
              const SectionLabel('Possible duplicates'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, d) in dups.indexed) ...[
                      if (i > 0) const CardDivider(),
                      CardRow(
                        title: '${d.a.name} · ${d.b.name}',
                        titleLines: 2,
                        subtitle: 'Tap to pick both',
                        onTap:
                            () => setState(() {
                              // Keep the one with more offerings.
                              final aRuns = counts[d.a.id]?.$2 ?? 0;
                              final bRuns = counts[d.b.id]?.$2 ?? 0;
                              final (k, g) =
                                  aRuns >= bRuns ? (d.a, d.b) : (d.b, d.a);
                              _keep = k.id;
                              _gone = g.id;
                            }),
                      ),
                    ],
                  ],
                ),
              ),
              const SectionLabel('Everyone listed'),
            ],
            if (profs.isEmpty)
              const Note('No professors listed here yet.')
            else
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, x) in profs.indexed) ...[
                      if (i > 0) const CardDivider(),
                      pick(x),
                    ],
                  ],
                ),
              ),
            if (keep != null && gone != null) ...[
              const SizedBox(height: Space.md),
              AppCard(
                color: p.hero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AFTER',
                      style: TypeScale.label.copyWith(
                        color: p.onHero,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${keep.name} · ${offerings(runs)}',
                      style: TypeScale.body.copyWith(
                        fontWeight: FontWeight.w800,
                        color: p.onHero,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Also known as ${[...keep.aliases, gone.name, ...gone.aliases].join(', ')}.',
                      style: TypeScale.caption.copyWith(
                        height: 1.45,
                        color: p.onHero,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'It rewrites every review and the '
                '${offerings(counts[gone.id]!.$2)} that name ${gone.name}, '
                'and cannot be undone.',
                style: TypeScale.caption.copyWith(
                  height: 1.45,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
            ],
            const SizedBox(height: Space.sm),
            Note(
              'It is logged with your name. A president merges only within '
              'their own department on their own campus.',
            ),
          ],
          bottom: BottomAction(
            child: PrimaryButton(
              label:
                  keep == null
                      ? 'Pick the one to keep'
                      : gone == null
                      ? 'Pick the duplicate'
                      : _busy
                      ? 'Merging…'
                      : 'Merge into ${keep.name}',
              onPressed:
                  keep == null || gone == null || _busy
                      ? null
                      : () => _merge(keep, gone),
            ),
          ),
        );
      },
    );
  }
}

/// `CrHome`'s "Taken by, this term": picked from the department's list,
/// never typed (§13.3). Up to two professors.
class TakenBy extends StatefulWidget {
  const TakenBy({
    super.key,
    required this.campus,
    required this.courseId,
    required this.offering,
    required this.onSaved,
  });

  final String campus, courseId;
  final Offering? offering;
  final VoidCallback onSaved;

  @override
  State<TakenBy> createState() => _TakenByState();
}

class _TakenByState extends State<TakenBy> {
  Future<void> _change(List<Professor> profs) async {
    final chosen = {...?widget.offering?.professors};
    final pal = AppPalette.of(context);
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setState) => SafeArea(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      0,
                      Space.lg,
                      Space.lg,
                    ),
                    children: [
                      Text(
                        'Who teaches ${widget.courseId}?',
                        style: TypeScale.title.copyWith(color: pal.text),
                      ),
                      Text(
                        'From the department list. Only a president can add a name.',
                        style: TypeScale.caption.copyWith(color: pal.textMuted),
                      ),
                      for (final x in profs)
                        if (!x.removed || chosen.contains(x.id))
                          CheckboxListTile(
                            value: chosen.contains(x.id),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              x.name,
                              style: TypeScale.body.copyWith(color: pal.text),
                            ),
                            onChanged:
                                (v) => setState(() {
                                  if (v == true && chosen.length < 2) {
                                    chosen.add(x.id);
                                  } else {
                                    chosen.remove(x.id);
                                  }
                                }),
                          ),
                      if (profs.isEmpty)
                        const Note(
                          'Nobody is listed for this department yet. Ask your '
                          'department president to add the professor.',
                        ),
                      const SizedBox(height: Space.sm),
                      PrimaryButton(
                        label: 'Save',
                        onPressed: () => Navigator.pop(context, chosen),
                      ),
                    ],
                  ),
                ),
          ),
    );
    if (picked == null) return;
    final o = widget.offering;
    try {
      await MaintainStore(roleStore!).save(
        Offering(
          courseId: widget.courseId,
          campus: widget.campus,
          term: maintainedTerm,
          weighted: o?.weighted ?? true,
          totalMarks: o?.totalMarks ?? 100,
          components: o?.components ?? const [],
          courseAverage: o?.courseAverage,
          professors: picked.toList(),
          updatedAt: o?.updatedAt ?? 0,
          outOf: o?.outOf,
        ),
        'Set who teaches ${widget.courseId} in ${termLabel(maintainedTerm)}',
      );
      widget.onSaved();
    } catch (e) {
      if (mounted) _say(context, problem(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Loaded<List<Professor>>(
      cacheKey: 'professors-taken|${widget.campus}|${deptOf(widget.courseId)}',
      load: () => _store.department(widget.campus, deptOf(widget.courseId)),
      peek: () => _store.peekDepartment(widget.campus, deptOf(widget.courseId)),
      builder: (context, profs, _) {
        final byId = {for (final x in profs) x.id: x};
        final ids = widget.offering?.professors ?? const <String>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: SectionLabel('Taken by, this term')),
                TextLink('Change', onTap: () => _change(profs)),
              ],
            ),
            AppCard(
              padding: EdgeInsets.zero,
              child: CardRow(
                leading: const IconTile(Icons.school_outlined, mint: true),
                title:
                    ids.isEmpty
                        ? 'Not set yet'
                        : ids
                            .map((id) => byId[id]?.name ?? 'Unknown')
                            .join(', '),
                titleLines: 2,
                subtitle: 'Picked from the department list',
                onTap: () => _change(profs),
              ),
            ),
          ],
        );
      },
    );
  }
}

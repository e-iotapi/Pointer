part of 'approvals.dart';

// ---- Applications ----------------------------------------------------------

/// Controls › Contributors › Applications: who applied, in the chosen scope.
class ApplicationsPage extends StatelessWidget {
  const ApplicationsPage({super.key, this.campus, this.dept});
  final String? campus, dept;

  @override
  Widget build(BuildContext context) => _ScopePage(
    title: 'Applications',
    campus: campus,
    dept: dept,
    body: (c, ds) => _AppsBody(campus: c, depts: ds),
  );
}

typedef _Apps = ({List<ContributorRequest> reqs, Map<String, String> names});

class _AppsBody extends StatefulWidget {
  const _AppsBody({required this.campus, required this.depts});
  final String campus;
  final List<String> depts;

  @override
  State<_AppsBody> createState() => _AppsBodyState();
}

class _AppsBodyState extends State<_AppsBody> with _Busy {
  ContributorStore get _contrib => ContributorStore(roleStore!);

  Future<_Apps> _load() async {
    final reqs = [
      for (final d in widget.depts)
        ...await _contrib.requests(widget.campus, d),
    ]..sort((a, b) => a.createdAt - b.createdAt);
    return (
      reqs: reqs,
      names: await _contrib.usernames([for (final r in reqs) r.email]),
    );
  }

  _Apps? _peek() {
    final all = <ContributorRequest>[];
    for (final d in widget.depts) {
      final r = _contrib.peekRequests(widget.campus, d);
      if (r == null) return null;
      all.addAll(r);
    }
    return (
      reqs: all,
      names: _contrib.peekUsernames([for (final r in all) r.email]),
    );
  }

  Future<void> _decline(ContributorRequest r, String who) async {
    final why = await askReason(
      context,
      title: 'Decline $who',
      subtitle: r.email,
      presets: declinePresets,
    );
    if (why == null || !mounted) return;
    await run(1, () => _contrib.decline(r, reason: why), 'Declined');
  }

  Future<void> _approveAll(_Apps d) async {
    final rs = [
      for (final r in d.reqs)
        if ((d.names[r.email] ?? '').isNotEmpty) r,
    ];
    if (rs.isEmpty ||
        !await confirm('Approve all', rs.length, 'applications')) {
      return;
    }
    await run(
      rs.length,
      () async {
        for (final r in rs) {
          try {
            await _contrib.approve(r);
          } catch (e) {
            debugPrint('$e');
            failed.add(d.names[r.email]!);
          }
          if (mounted) setState(() => done++);
        }
      },
      'Approved',
      skipped: d.reqs.length - rs.length,
    );
  }

  Future<void> _rejectAll(
    List<ContributorRequest> rs,
    Map<String, String> names,
  ) async {
    if (!await confirm('Reject all', rs.length, 'applications')) return;
    if (!mounted) return;
    final why = await askReason(
      context,
      title: 'Reject ${rs.length} applications',
      subtitle: 'One reason for all of them',
      presets: declinePresets,
    );
    if (why == null || !mounted) return;
    await run(rs.length, () async {
      for (final r in rs) {
        try {
          await _contrib.decline(r, reason: why);
        } catch (e) {
          debugPrint('$e');
          failed.add(
            (names[r.email] ?? '').isEmpty ? noUsername : names[r.email]!,
          );
        }
        if (mounted) setState(() => done++);
      }
    }, 'Rejected');
  }

  @override
  Widget build(BuildContext context) => Loaded<_Apps>(
    key: ValueKey('${widget.campus}|${widget.depts.join(',')}|$loads'),
    cacheKey: 'apps|${widget.campus}|${widget.depts.join(',')}',
    load: _load,
    peek: _peek,
    gated: (context, d, reload, saved) {
      final off = saved || busy;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          status,
          if (d.reqs.isNotEmpty) ...[
            _Duo(
              yes: 'Approve all',
              no: 'Reject all',
              onYes: () => _approveAll(d),
              onNo: () => _rejectAll(d.reqs, d.names),
              off: off,
              yesOff: !d.reqs.any((r) => (d.names[r.email] ?? '').isNotEmpty),
            ),
            const SizedBox(height: Space.sm),
          ],
          if (d.reqs.isEmpty) const Note('No applications are waiting.'),
          for (final r in d.reqs)
            _RequestCard(
              r,
              username: d.names[r.email] ?? '',
              off: off,
              onApprove: () => run(1, () => _contrib.approve(r), 'Approved'),
              onDecline:
                  () => _decline(
                    r,
                    nameWithUsername(r.name, d.names[r.email] ?? ''),
                  ),
            ),
        ],
      );
    },
  );
}

// ---- Links -----------------------------------------------------------------

/// Controls › Contributors › Links: the links waiting, with course and type
/// filters and a search.
class ContribLinksPage extends StatelessWidget {
  const ContribLinksPage({super.key, this.campus, this.dept});
  final String? campus, dept;

  @override
  Widget build(BuildContext context) => _ScopePage(
    title: 'Links',
    campus: campus,
    dept: dept,
    body: (c, ds) => _LinksBody(campus: c, depts: ds),
  );
}

typedef _LinkRow =
    ({PendingBatch b, ({String id, String title, String url}) l});
typedef _Links =
    ({List<PendingBatch> batches, Map<String, List<String>> courses});

const _allChoice = '*';

class _LinksBody extends StatefulWidget {
  const _LinksBody({required this.campus, required this.depts});
  final String campus;
  final List<String> depts;

  @override
  State<_LinksBody> createState() => _LinksBodyState();
}

class _LinksBodyState extends State<_LinksBody> with _Busy {
  final _search = TextEditingController();
  String _course = _allChoice, _type = _allChoice;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<_Links> _load() async {
    final batches = [
      for (final d in widget.depts)
        ...await resourceStore!.pending(widget.campus, d),
    ]..sort((a, b) => a.at - b.at);
    return (
      batches: batches,
      courses: await resourceStore!.pendingCourses([
        for (final b in batches)
          for (final l in b.links) l.id,
      ]),
    );
  }

  _Links? _peek() {
    final all = <PendingBatch>[];
    for (final d in widget.depts) {
      final b = resourceStore?.peekPending(widget.campus, d);
      if (b == null) return null;
      all.addAll(b);
    }
    return (batches: all, courses: const {});
  }

  /// The link's type: the kind its address says (YouTube, Drive, ...).
  String _kind(String url) => kindOf(Uri.tryParse(url)?.host ?? '');

  /// [d]'s links that pass the course and type filters and the search (a
  /// username, name, title, address or link name; not a course or a type).
  List<_LinkRow> _shown(_Links d) {
    final q = _search.text.trim().toLowerCase();
    bool has(String s) => s.toLowerCase().contains(q);
    return [
      for (final b in d.batches)
        for (final l in b.links)
          if ((_course == _allChoice ||
                  (d.courses[l.id] ?? const []).contains(_course)) &&
              (_type == _allChoice || _kind(l.url) == _type) &&
              (q.isEmpty || has(b.username) || has(l.title) || has(l.url)))
            (b: b, l: l),
    ];
  }

  PendingBatch _with(
    PendingBatch b,
    List<({String id, String title, String url})> links,
  ) => PendingBatch(
    id: b.id,
    campus: b.campus,
    dept: b.dept,
    email: b.email,
    username: b.username,
    at: b.at,
    links: links,
  );

  /// Approves the [ids] links of [b], one at a time so progress shows. The
  /// store is given the batch as it stands, so the last link clears it. One
  /// that cannot be approved (past its 15 days, or refused) is noted in
  /// [failed] and the rest go on.
  Future<void> _approve(PendingBatch b, Set<String> ids) async {
    var queued = b.links;
    for (final l in b.links.where((l) => ids.contains(l.id))) {
      try {
        await resourceStore!.approve(_with(b, queued), linkIds: {l.id});
        queued = [
          for (final q in queued)
            if (q.id != l.id) q,
        ];
      } on LinkExpired {
        failed.add('${l.title} (expired, reject it)');
      } catch (e) {
        debugPrint('$e');
        failed.add(l.title);
      }
      if (mounted) setState(() => done++);
    }
  }

  Future<void> _reject(PendingBatch b, Set<String> ids, String reason) async {
    var rest = b.links;
    for (final l in b.links.where((l) => ids.contains(l.id))) {
      try {
        await resourceStore!.reject(
          _with(b, rest),
          linkIds: {l.id},
          reason: reason,
        );
        rest = [
          for (final q in rest)
            if (q.id != l.id) q,
        ];
      } catch (e) {
        debugPrint('$e');
        failed.add(l.title);
      }
      if (mounted) setState(() => done++);
    }
  }

  /// [rows] grouped back into their batches, as (batch, link ids).
  List<(PendingBatch, Set<String>)> _groups(List<_LinkRow> rows) {
    final by = <String, (PendingBatch, Set<String>)>{};
    for (final r in rows) {
      by
          .putIfAbsent('${r.b.dept}|${r.b.id}', () => (r.b, <String>{}))
          .$2
          .add(r.l.id);
    }
    return by.values.toList();
  }

  Future<void> _approveRows(List<_LinkRow> rows) async {
    if (!await confirm('Approve all', rows.length, 'links')) return;
    await run(rows.length, () async {
      for (final (b, ids) in _groups(rows)) {
        await _approve(b, ids);
      }
    }, 'Approved');
  }

  Future<void> _rejectRows(List<_LinkRow> rows, {String? who}) async {
    final n = rows.length;
    if (who == null && !await confirm('Reject all', n, 'links')) return;
    if (!mounted) return;
    final why = await askReason(
      context,
      title: 'Reject $n ${n == 1 ? 'link' : 'links'}',
      subtitle: who ?? 'One reason for all of them',
    );
    if (why == null || !mounted) return;
    await run(n, () async {
      for (final (b, ids) in _groups(rows)) {
        await _reject(b, ids, why);
      }
    }, n == 1 ? 'Link rejected' : 'Links rejected');
  }

  @override
  Widget build(BuildContext context) => Loaded<_Links>(
    key: ValueKey('${widget.campus}|${widget.depts.join(',')}|$loads'),
    cacheKey: 'plinks|${widget.campus}|${widget.depts.join(',')}',
    load: _load,
    peek: _peek,
    gated: (context, d, reload, saved) {
      final off = saved || busy;
      final rows = _shown(d);
      final courses =
          ({for (final c in d.courses.values) ...c}.toList()..sort());
      final types =
          ({
              for (final b in d.batches)
                for (final l in b.links) _kind(l.url),
            }.toList()
            ..sort());
      if (_course != _allChoice && !courses.contains(_course)) {
        _course = _allChoice;
      }
      if (_type != _allChoice && !types.contains(_type)) {
        _type = _allChoice;
      }
      Widget pick(
        String label,
        String v,
        List<String> opts,
        ValueChanged<String> on,
      ) => _select(context, label, v, [
        (_allChoice, 'All'),
        for (final o in opts) (o, o),
      ], on);
      final byBatch = <String, List<_LinkRow>>{};
      for (final r in rows) {
        (byBatch['${r.b.dept}|${r.b.id}'] ??= []).add(r);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: Space.sm,
            children: [
              pick(
                'Course',
                _course,
                courses,
                (v) => setState(() => _course = v),
              ),
              pick('Link type', _type, types, (v) => setState(() => _type = v)),
            ],
          ),
          const SizedBox(height: Space.sm),
          SearchBox(
            controller: _search,
            hint: 'Search username, title or link',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.sm),
          status,
          if (rows.isNotEmpty) ...[
            _Duo(
              yes: 'Approve all',
              no: 'Reject all',
              onYes: () => _approveRows(rows),
              onNo: () => _rejectRows(rows),
              off: off,
            ),
            const SizedBox(height: Space.sm),
          ],
          if (rows.isEmpty) const Note('No links are waiting.'),
          for (final rs in byBatch.values)
            _BatchCard(
              rs.first.b,
              shown: [for (final r in rs) r.l],
              off: off,
              onApprove: () => _approveRows2(rs),
              onReject:
                  () => _rejectRows(
                    rs,
                    who:
                        rs.first.b.username.isEmpty
                            ? noUsername
                            : rs.first.b.username,
                  ),
            ),
        ],
      );
    },
  );

  /// One card's Approve: no confirmation, as before.
  Future<void> _approveRows2(List<_LinkRow> rows) => run(rows.length, () async {
    for (final (b, ids) in _groups(rows)) {
      await _approve(b, ids);
    }
  }, 'Approved');
}

// ---- Contributors list -----------------------------------------------------

/// Controls › Contributors › Contributors: who holds the role, with Revoke.
class ContribListPage extends StatelessWidget {
  const ContribListPage({super.key, this.campus, this.dept});
  final String? campus, dept;

  @override
  Widget build(BuildContext context) => _ScopePage(
    title: 'Contributors',
    campus: campus,
    dept: dept,
    body: (c, ds) => _ListBody(campus: c, depts: ds),
  );
}

typedef _Who = ({List<Grant> grants, Map<String, String> names});

class _ListBody extends StatefulWidget {
  const _ListBody({required this.campus, required this.depts});
  final String campus;
  final List<String> depts;

  @override
  State<_ListBody> createState() => _ListBodyState();
}

class _ListBodyState extends State<_ListBody> with _Busy {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  ContributorStore get _contrib => ContributorStore(roleStore!);

  List<Grant> _live(List<Grant> g) {
    final now = DateTime.now();
    return [
      for (final x in g)
        if (x.role == GrantRole.contributor &&
            x.liveAt(now) &&
            widget.depts.contains(x.dept))
          x,
    ];
  }

  Future<_Who> _load() async {
    final g = _live(await roleStore!.roster(campus: widget.campus));
    return (
      grants: g,
      names: await _contrib.usernames([for (final x in g) x.email]),
    );
  }

  _Who? _peek() {
    final g = roleStore?.peekRoster(campus: widget.campus);
    if (g == null) return null;
    final l = _live(g);
    return (
      grants: l,
      names: _contrib.peekUsernames([for (final x in l) x.email]),
    );
  }

  Future<void> _revoke(Grant g, String who) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RevokeDialog(who),
    );
    if (reason == null || !mounted) return;
    await run(
      1,
      () => _contrib.revoke(g, reason: reason.isEmpty ? null : reason),
      'Revoked',
    );
  }

  @override
  Widget build(BuildContext context) =>
      // The list is the roster, which a role without readAuditAndRoster is
      // refused.
      !myRoles.value.may(Capability.readAuditAndRoster, campus: widget.campus)
          ? const Note('Your role cannot see the list of contributors.')
          : _list();

  Widget _list() => Loaded<_Who>(
    key: ValueKey('${widget.campus}|${widget.depts.join(',')}|$loads'),
    cacheKey: 'clist|${widget.campus}|${widget.depts.join(',')}',
    load: _load,
    peek: _peek,
    gated: (context, d, reload, saved) {
      final off = saved || busy;
      final q = _search.text.trim().toLowerCase();
      final rows = [
        for (final g in d.grants)
          if (q.isEmpty ||
              g.name.toLowerCase().contains(q) ||
              (d.names[g.email] ?? '').toLowerCase().contains(q))
            g,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchBox(
            controller: _search,
            hint: 'Search name or username',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.sm),
          status,
          if (rows.isEmpty) const Note('No contributors here.'),
          for (final g in rows)
            _ContributorRow(
              g,
              who: nameWithUsername(g.name, d.names[g.email] ?? ''),
              off: off,
              onRevoke:
                  () => _revoke(
                    g,
                    nameWithUsername(g.name, d.names[g.email] ?? ''),
                  ),
            ),
        ],
      );
    },
  );
}

// ---- Activity log ----------------------------------------------------------

/// Controls › Contributors › Activity log: the contributor log, like the
/// audit log but by username.
class ContribLogPage extends StatelessWidget {
  const ContribLogPage({super.key, this.campus, this.dept});
  final String? campus, dept;

  @override
  Widget build(BuildContext context) => _ScopePage(
    title: 'Activity log',
    campus: campus,
    dept: dept,
    body:
        (c, ds) =>
            contribLogOn
                ? _LogBody(campus: c, depts: ds)
                : const Note(activityOffNote),
  );
}

typedef _Log = ({List<ContribLogEntry> log, Map<String, String> names});

class _LogBody extends StatelessWidget {
  const _LogBody({required this.campus, required this.depts});
  final String campus;
  final List<String> depts;

  ContributorStore get _contrib => ContributorStore(roleStore!);

  @override
  Widget build(BuildContext context) => Loaded<_Log>(
    key: ValueKey('log|$campus|${depts.join(',')}'),
    cacheKey: 'alog|$campus|${depts.join(',')}',
    load: () async {
      final log = [for (final d in depts) ...await _contrib.activity(campus, d)]
        ..sort((a, b) => b.at - a.at);
      final shown = log.take(activityCap).toList();
      return (
        log: shown,
        names: await _contrib.usernames([for (final e in shown) e.subject]),
      );
    },
    peek: () {
      final all = <ContribLogEntry>[];
      for (final d in depts) {
        final l = _contrib.peekActivity(campus, d);
        if (l == null) return null;
        all.addAll(l);
      }
      all.sort((a, b) => b.at - a.at);
      final shown = all.take(activityCap).toList();
      return (
        log: shown,
        names: _contrib.peekUsernames([for (final e in shown) e.subject]),
      );
    },
    builder: (context, d, reload) {
      final p = AppPalette.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.log.isEmpty) const Note('No contributor activity yet.'),
          if (d.log.isNotEmpty)
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, e) in d.log.indexed) ...[
                    if (i > 0) const CardDivider(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(15, 11, 15, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            activityWho(e, d.names[e.subject] ?? ''),
                            style: TypeScale.section.copyWith(color: p.text),
                          ),
                          Text(
                            activityText(e, d.names[e.subject] ?? ''),
                            style: TypeScale.body.copyWith(color: p.text),
                          ),
                          Text(
                            ago(DateTime.fromMillisecondsSinceEpoch(e.at)),
                            style: TypeScale.caption.copyWith(
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (d.log.length >= activityCap)
            const Note('Showing the latest $activityCap entries.'),
        ],
      );
    },
  );
}

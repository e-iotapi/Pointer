import 'package:cgpa_calculator/admin/volunteers.dart' show deptsReached;
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/sheets/pick_sheet.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/core/models/programmes.dart' show Campus;
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/contrib/contributor_store.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart' show contribLogOn;
import 'package:cgpa_calculator/core/resources/resource_store.dart'
    show LinkExpired;
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/admin/views/admin_approvals_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_approvals_view_model.g.dart';

/// Presets on the Reason sheet when links are rejected.
const reasonPresets = ['Needs access', 'Wrong course', 'Not useful', 'Other'];

/// Presets when an application is declined.
const declinePresets = [
  'Not a good fit',
  'Broken or private link',
  'Wrong department or course',
  'Duplicate of an existing link',
  'Other',
];

/// Asks why: a preset or a note, then Send. Null when dismissed.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  String? subtitle,
  List<String> presets = reasonPresets,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  builder:
      (_) => ReasonSheet(title: title, subtitle: subtitle, presets: presets),
);

class ReasonSheet extends StatefulWidget {
  const ReasonSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.presets = reasonPresets,
  });
  final String title;
  final String? subtitle;
  final List<String> presets;

  @override
  State<ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<ReasonSheet> {
  final _note = TextEditingController();
  String? _preset, _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _send() {
    final n = _note.text.trim();
    final text = [
      if (_preset != null) _preset!,
      if (n.isNotEmpty) n,
    ].join(': ');
    if (text.isEmpty) {
      return setState(() => _error = 'Pick a reason or write one.');
    }
    Navigator.of(
      context,
    ).pop(text.length > 200 ? text.substring(0, 200) : text);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 30,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.outline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TypeScale.title.copyWith(
                            fontSize: 21,
                            letterSpacing: -0.5,
                            color: p.text,
                          ),
                        ),
                        if (widget.subtitle != null)
                          Text(
                            widget.subtitle!,
                            style: TypeScale.caption.copyWith(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Material(
                    color: p.chipFill,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(context),
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: p.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _Cap('REASON · THEY SEE THIS'),
              const SizedBox(height: 10),
              ChoicePills<String>(
                small: true,
                values: widget.presets,
                selected: _preset,
                label: (s) => s,
                onSelected:
                    (s) => setState(() {
                      _preset = _preset == s ? null : s;
                      _error = null;
                    }),
              ),
              const SizedBox(height: 12),
              _Cap('NOTE · THEY SEE IT'),
              const SizedBox(height: 5),
              AppTextField(
                controller: _note,
                label: 'Say what to fix',
                fill: p.surface,
                error: _error,
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 28),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: SheetButton(
                      'Cancel',
                      onTap: () => Navigator.pop(context),
                    ),
                  ),
                  Expanded(
                    child: SheetButton(
                      'Send',
                      onTap: _send,
                      fill: p.rejectedTone.text,
                      fg: p.background,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cap extends StatelessWidget {
  const _Cap(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TypeScale.label.copyWith(
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.5,
      color: AppPalette.of(context).textMuted,
    ),
  );
}

/// What the Contributors hub lists, in order (the owner may reorder or
/// relabel them here); each row opens its own page.
enum ContribPage {
  applications('Applications', Icons.how_to_reg_outlined),
  links('Links', Icons.link_rounded),
  list('Contributors', Icons.group_outlined),
  log('Activity log', Icons.history_rounded);

  const ContribPage(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// What the Activity log says while contributors still write to the main
/// audit log (the `POINTER_CONTRIB_LOG` define is off).
const activityOffNote = 'Activity starts once the contributor log is live.';

/// "Name (username)", or just the name or the username when only one is known.
String nameWithUsername(String name, String username) =>
    name.isEmpty
        ? username
        : username.isEmpty
        ? name
        : '$name ($username)';

/// What approvers call a contributor who has no username (never a real name
/// or an address).
const noUsername = 'a contributor';

/// What the Activity log shows for a contributor: their username, else
/// [noUsername].
String activityWho(ContribLogEntry e, String username) =>
    username.isNotEmpty ? username : noUsername;

/// What happened, with the contributor named by username (or [noUsername]):
/// the stored text carries their name, so the name is swapped out.
String activityText(ContribLogEntry e, String username) =>
    e.subjectName.isEmpty
        ? e.summary
        : e.summary.replaceAll(
          e.subjectName,
          username.isEmpty ? noUsername : username,
        );

/// The "All departments" choice of the Department dropdown.
const _allDepts = '*';

/// The departments of [campus] I approve in.
List<String> _deptsFor(String campus) => [
  for (final d in deptsReached(Capability.approveContributors, campus))
    if (departmentsAt(campus).contains(d)) d,
];

/// The campuses I approve on (the dropdown offers only these).
List<String> _myCampuses() => [
  for (final c in Campus.values)
    if (_deptsFor(c.name).isNotEmpty) c.name,
];

/// Controls › Tools › Contributors: the hub. One card, one row per page.
class ContributorsPage extends StatelessWidget {
  const ContributorsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final go = {
      ContribPage.applications: Routes.adminContribApplications,
      ContribPage.links: Routes.adminContribLinks,
      ContribPage.list: Routes.adminContribList,
      ContribPage.log: Routes.adminContribLog,
    };
    return PageFrame(
      header: const AdminApprovalsView(
        state: AdminApprovalsData(),
        actions: AdminApprovalsActions(),
      ),
      children: [
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, pg) in ContribPage.values.indexed) ...[
                if (i > 0) const CardDivider(),
                CardRow(
                  leading: IconTile(pg.icon),
                  title: pg.label,
                  minHeight: 56,
                  onTap: () => openRoute(context, go[pg]!),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A labelled select as the reviews filters draw it: the label over a
/// [SelectRow] that opens [pickSheet]. With [onChanged] null (one choice) the
/// row is plain.
Widget _select(
  BuildContext context,
  String label,
  String value,
  List<(String, String)> items,
  ValueChanged<String>? onChanged,
) => Expanded(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionLabel(label),
      SelectRow(
        text:
            items.where((i) => i.$1 == value).map((i) => i.$2).firstOrNull ??
            value,
        onTap:
            onChanged == null
                ? null
                : () async {
                  final v = await pickSheet<String>(
                    context,
                    title: label,
                    selected: value,
                    options: items,
                  );
                  if (v != null) onChanged(v.value);
                },
      ),
    ],
  ),
);

/// A page of the Contributors tools: its header, the Campus and Department
/// dropdowns (only what I may approve; disabled when there is one choice),
/// then [body] for the chosen scope. [campus] and [dept] pin the start.
class _ScopePage extends StatefulWidget {
  const _ScopePage({
    required this.title,
    required this.body,
    this.campus,
    this.dept,
  });
  final String title;
  final String? campus, dept;
  final Widget Function(String campus, List<String> depts) body;

  @override
  State<_ScopePage> createState() => _ScopePageState();
}

class _ScopePageState extends State<_ScopePage> {
  // A pinned campus or department (the maintain route gates it) is kept even
  // when my reach list does not name it.
  late final List<String> _campuses = [
    ..._myCampuses(),
    if (widget.campus != null && !_myCampuses().contains(widget.campus))
      widget.campus!,
  ];
  late String _campus =
      _campuses.contains(widget.campus)
          ? widget.campus!
          : _campuses.contains(viewCampus())
          ? viewCampus()!
          : (_campuses.firstOrNull ?? 'goa');
  late String _dept = widget.dept ?? _allDepts;

  List<String> get _depts => [
    ..._deptsFor(_campus),
    if (widget.dept != null && !_deptsFor(_campus).contains(widget.dept))
      widget.dept!,
  ];

  /// The dropdown's value: [_dept] when it is one of mine, else All (or the
  /// only department).
  String get _deptValue =>
      _depts.contains(_dept)
          ? _dept
          : (_depts.length == 1 ? _depts.first : _allDepts);

  @override
  Widget build(BuildContext context) {
    final header = PageHeader(eyebrow: 'CONTRIBUTORS', title: widget.title);
    if (_campuses.isEmpty) {
      return PageFrame(
        header: header,
        children: const [Note('You do not approve contributors anywhere.')],
      );
    }
    final depts = _depts;
    final value = _deptValue;
    final chosen = value == _allDepts ? depts : [value];
    return PageFrame(
      header: header,
      children: [
        Row(
          spacing: Space.sm,
          children: [
            _select(
              context,
              'Campus',
              _campus,
              [for (final c in _campuses) (c, campusName(c))],
              _campuses.length > 1 && widget.campus == null
                  ? (c) => setState(() {
                    _campus = c;
                    _dept = _allDepts;
                  })
                  : null,
            ),
            _select(
              context,
              'Department',
              value,
              [
                if (depts.length > 1) (_allDepts, 'All'),
                for (final d in depts) (d, departmentName(d)),
              ],
              depts.length > 1 && widget.dept == null
                  ? (d) => setState(() => _dept = d)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        widget.body(_campus, chosen),
      ],
    );
  }
}

/// What the pages share: a locked screen while writes run, a count, a
/// refusal shown, and a reload.
mixin _Busy<T extends StatefulWidget> on State<T> {
  int loads = 0, done = 0, total = 0;
  bool busy = false;
  String? error;
  final failed = <String>[];

  void say(String text) =>
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> run(
    int n,
    Future<void> Function() f,
    String doneText, {
    int skipped = 0,
  }) async {
    setState(() {
      busy = true;
      total = n;
      done = 0;
      error = null;
      failed.clear();
    });
    try {
      await f();
      final skip = skipped > 0 ? ' $skipped skipped (no username).' : '';
      if (failed.isNotEmpty) {
        if (mounted) {
          setState(
            () =>
                error =
                    '${n - failed.length} of $n done, ${failed.length} failed: '
                    '${failed.join('; ')}.$skip',
          );
        }
      } else if (mounted) {
        say('$doneText.$skip'.trim());
      }
    } catch (e) {
      if (mounted) setState(() => error = problem(e));
    }
    if (mounted) {
      setState(() {
        busy = false;
        loads++;
      });
    }
  }

  Widget get status => Column(
    children: [
      if (busy) Notice(text: TextSpan(text: 'Working on $done of $total…')),
      if (error != null) Notice(warning: true, text: TextSpan(text: error)),
    ],
  );

  /// Asks to confirm a bulk action on [n] [what]; true when confirmed.
  Future<bool> confirm(String verb, int n, String what) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (_) => IconDialog(
              icon: Icons.fact_check_outlined,
              title:
                  '$verb $n ${n == 1 ? what.substring(0, what.length - 1) : what}?',
              body: 'This acts on the $n shown now, one by one.',
              primary: verb,
              secondary: 'Cancel',
            ),
      ) ==
      true;
}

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

/// A board card (radius 20, 12 / 14 padding) holding its content.
class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: AppCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: children,
      ),
    ),
  );
}

/// The name, a muted line under it, and an optional tag at the right.
class _Head extends StatelessWidget {
  const _Head(this.title, this.sub, {this.tag, this.tone});
  final String title, sub;
  final String? tag;
  final GradeTone? tone;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TypeScale.body.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TypeScale.caption.copyWith(
                  fontSize: 10.5,
                  height: 1.45,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ),
        if (tag != null)
          Container(
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (tone ?? GradeTone(p.chipFill, p.icon)).fill,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              tag!,
              style: TypeScale.label.copyWith(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: (tone ?? GradeTone(p.chipFill, p.icon)).text,
              ),
            ),
          ),
      ],
    );
  }
}

/// Two equal 42-tall pills: the refusal outlined, the approval in ink.
class _Duo extends StatelessWidget {
  const _Duo({
    required this.yes,
    required this.no,
    required this.onYes,
    required this.onNo,
    required this.off,
    this.yesOff = false,
  });
  final String yes, no;
  final VoidCallback onYes, onNo;
  final bool off, yesOff;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget pill(String label, VoidCallback tap, bool ink) {
      final dim = off || (ink && yesOff);
      final a = dim ? .5 : 1.0;
      return Expanded(
        child: Material(
          color: (ink ? p.inverse : p.surface).withValues(alpha: a),
          shape: StadiumBorder(
            side:
                ink
                    ? BorderSide.none
                    : BorderSide(color: p.outline.withValues(alpha: a)),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: dim ? null : tap,
            child: SizedBox(
              height: 42,
              child: Center(
                child: Text(
                  label,
                  style: TypeScale.body.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: (ink ? p.onInverse : p.text).withValues(alpha: a),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      spacing: 8,
      children: [pill(yes, onYes, true), pill(no, onNo, false)],
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(
    this.r, {
    required this.username,
    required this.off,
    required this.onApprove,
    required this.onDecline,
  });
  final ContributorRequest r;
  final String username;
  final bool off;
  final VoidCallback onApprove, onDecline;

  @override
  Widget build(BuildContext context) => _Card(
    children: [
      _Head(
        nameWithUsername(r.name, username).isEmpty
            ? r.email
            : nameWithUsername(r.name, username),
        '${r.email} · ${ago(DateTime.fromMillisecondsSinceEpoch(r.createdAt))}',
      ),
      _Duo(
        yes: 'Approve',
        no: 'Deny',
        onYes: onApprove,
        onNo: onDecline,
        off: off,
        yesOff: username.isEmpty,
      ),
      if (username.isEmpty)
        Text(
          'No username yet: they need to apply again.',
          style: TypeScale.caption.copyWith(
            color: AppPalette.of(context).textMuted,
          ),
        ),
    ],
  );
}

class _BatchCard extends StatelessWidget {
  const _BatchCard(
    this.b, {
    required this.shown,
    required this.off,
    required this.onApprove,
    required this.onReject,
  });
  final PendingBatch b;
  final List<({String id, String title, String url})> shown;
  final bool off;
  final VoidCallback onApprove, onReject;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final n = shown.length;
    final used = DateTime.now().millisecondsSinceEpoch - b.at;
    final left = ((contributorWindow.inMilliseconds - used) /
            Duration.millisecondsPerDay)
        .ceil()
        .clamp(0, 15);
    // ponytail: "urgent" is three days or fewer, a guess at the board's 2.
    final urgent = left <= 3;
    return _Card(
      children: [
        _Head(
          '${b.username.isEmpty ? noUsername : b.username} · $n ${n == 1 ? 'link' : 'links'}',
          '${b.dept} Department · $left ${left == 1 ? 'day' : 'days'} left',
          tag: urgent ? 'URGENT' : 'WAITING',
          tone: urgent ? p.rejectedTone : p.waitingTone,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in shown)
              InkWell(
                onTap: () => openUrl(l.url),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 28),
                  child: Row(
                    spacing: 6,
                    children: [
                      Icon(Icons.link_rounded, size: 14, color: p.accent),
                      Expanded(
                        child: Text(
                          l.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TypeScale.body.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        _Duo(
          yes: 'Approve',
          no: 'Reject',
          onYes: onApprove,
          onNo: onReject,
          off: off,
        ),
      ],
    );
  }
}

class _ContributorRow extends StatelessWidget {
  const _ContributorRow(
    this.g, {
    required this.who,
    required this.off,
    required this.onRevoke,
  });
  final Grant g;
  final String who;
  final bool off;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final at = g.grantedAt;
    return _Card(
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _Head(
                who.isEmpty ? g.name : who,
                at == null ? '' : 'approved ${shortDay(at)}',
              ),
            ),
            Material(
              color: Colors.transparent,
              shape: StadiumBorder(
                side: BorderSide(
                  color: p.outline.withValues(alpha: off ? .5 : 1),
                ),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: off ? null : onRevoke,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  child: Text(
                    'Revoke',
                    style: TypeScale.body.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.rejectedTone.text.withValues(
                        alpha: off ? .5 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RevokeDialog extends StatefulWidget {
  const _RevokeDialog(this.name);
  final String name;

  @override
  State<_RevokeDialog> createState() => _RevokeDialogState();
}

class _RevokeDialogState extends State<_RevokeDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppDialog(
      title: 'Revoke ${widget.name}?',
      body:
          'They can’t add or edit links any more. Links they published '
          'stay up, and their points stay. They can apply again.',
      content: TextField(
        controller: _reason,
        maxLength: 200,
        maxLines: 2,
        minLines: 1,
        style: appFieldStyle(p),
        cursorColor: p.text,
        decoration: appFieldDecoration(
          p,
          label: 'Reason (optional)',
          hint: 'Shared with them in their inbox',
        ),
      ),
      actions: [
        DialogAction('Keep contributor', onTap: () => Navigator.pop(context)),
        DialogAction(
          'Revoke',
          danger: true,
          onTap: () => Navigator.pop(context, _reason.text.trim()),
        ),
      ],
    );
  }
}

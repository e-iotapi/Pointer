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

part 'approvals_pages.dart';
part 'approvals_cards.dart';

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

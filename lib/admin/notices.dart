import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/notice_popup.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/row_group.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:flutter/material.dart';

const _campuses = ['goa', 'hyderabad', 'pilani'];

/// The [ChoicePills] value for "every campus at once".
const _everyCampus = 'all';

/// Durations offered, in days. Three months is 89, not 90: the rules cap
/// `until` at now + 90 days by the server clock, and a fast client clock
/// would trip it.
const noticeDurations = [
  (7, '1 week'),
  (14, '2 weeks'),
  (30, '1 month'),
  (89, '3 months'),
];

/// The kinds a broadcast may be (`request` is inbox only, 17_notices.rules).
const _kinds = [NoticeKind.news, NoticeKind.update, NoticeKind.alert];

String _kindLabel(NoticeKind k) => switch (k) {
  NoticeKind.news => 'News',
  NoticeKind.update => 'Update',
  NoticeKind.alert => 'Alert',
  NoticeKind.request => 'Request',
};

String _deptLabel(String d) => d == 'all' ? 'Whole campus' : departmentName(d);

/// Campuses [reach] posts to.
List<String> noticeCampuses(List<Reach> reach) =>
    reach.any((r) => r.campus == 'all')
        ? _campuses
        : [
          for (final c in _campuses)
            if (reach.any((r) => r.campus == c)) c,
        ];

/// Departments [reach] posts to on [campus] (`all` for every campus at
/// once): `all` (the whole campus) and every department when a reach is not
/// narrowed, else only the listed ones.
List<String> noticeDepts(List<Reach> reach, String campus) {
  final here = [
    for (final r in reach)
      if (r.campus == 'all' || r.campus == campus) r,
  ];
  if (here.any((r) => r.dept == null || r.dept == 'all')) {
    final ds =
        campus == _everyCampus ? departments.keys : departmentsAt(campus);
    return ['all', ...ds, genDept];
  }
  return {for (final r in here) r.dept!}.toList();
}

/// Controls › Notices (`/admin/notices`): compose a broadcast notice for the
/// campuses and departments the person reaches (`postNotices`), preview it,
/// post it, and remove posted ones (`17_notices.rules`).
class AdminNoticesPage extends StatefulWidget {
  const AdminNoticesPage({super.key, this.store, this.sink});

  /// Overrides the store (tests); else one is built from `roleStore`.
  final NoticeStore? store;

  /// Overrides the telemetry sink (tests); else the app's `telemetry`.
  final Telemetry? sink;

  @override
  State<AdminNoticesPage> createState() => _AdminNoticesPageState();
}

class _AdminNoticesPageState extends State<AdminNoticesPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _label = TextEditingController();
  final _link = TextEditingController();
  late final NoticeStore _store =
      widget.store ?? NoticeStore.fromRoles(roleStore!);
  late String _campus;
  late String _dept;
  late String _listCampus;
  NoticeKind _kind = NoticeKind.news;
  NoticePriority _prio = NoticePriority.normal;
  int _days = 30;
  bool _tried = false;
  bool _busy = false;
  bool _didPost = false;
  List<NoticeItem>? _items;
  String? _loadError;

  MyRoles get _me => effectiveRoles;
  List<Reach> get _reach => _me.reach(Capability.postNotices);

  List<String> get _targets {
    final cs = noticeCampuses(_reach);
    return [...cs, if (cs.length == _campuses.length) _everyCampus];
  }

  @override
  void initState() {
    super.initState();
    _campus = _targets.firstOrNull ?? 'goa';
    _dept = noticeDepts(_reach, _campus).firstOrNull ?? 'all';
    _listCampus = _campus == _everyCampus ? _campuses.first : _campus;
    if (_targets.isNotEmpty) _reload();
  }

  @override
  void dispose() {
    final hadInput = [
      _title,
      _body,
      _label,
      _link,
    ].any((c) => c.text.trim().isNotEmpty);
    if (!_didPost) {
      TelemetryFunnels.formAbandoned(
        'notice',
        hadInput: hadInput,
        sink: widget.sink,
      );
    }
    for (final c in [_title, _body, _label, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _reload() async {
    final campus = _listCampus;
    if (_items != null || _loadError != null) {
      setState(() {
        _items = null;
        _loadError = null;
      });
    }
    try {
      final all = await _store.broadcast(campus);
      if (!mounted || campus != _listCampus) return;
      setState(
        () =>
            _items = [
              for (final n in all)
                if (!n.isExpired()) n,
            ],
      );
    } on Object catch (e) {
      if (mounted && campus == _listCampus) {
        setState(() => _loadError = problem(e));
      }
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(text)));

  String? get _titleError {
    final t = _title.text.trim();
    if (t.length > noticeTitleMax) return 'At most $noticeTitleMax characters';
    return _tried && t.isEmpty ? 'Enter a title' : null;
  }

  String? get _bodyError =>
      _body.text.trim().length > noticeBodyMax
          ? 'At most $noticeBodyMax characters'
          : null;

  /// The button as typed: null when both boxes are empty.
  NoticeButton? get _typedButton {
    final label = _label.text.trim();
    final link = _link.text.trim();
    if (label.isEmpty && link.isEmpty) return null;
    return link.startsWith('/')
        ? NoticeButton(label: label, route: link)
        : NoticeButton(label: label, url: link);
  }

  String? get _labelError {
    final label = _label.text.trim();
    if (label.length > noticeButtonLabelMax) {
      return 'At most $noticeButtonLabelMax characters';
    }
    return label.isEmpty && _link.text.trim().isNotEmpty
        ? 'Name the button'
        : null;
  }

  String? get _linkError {
    final b = _typedButton;
    // An over-long label is the label's error, not the link's.
    if (b == null || b.label.isEmpty || b.label.length > noticeButtonLabelMax) {
      return null;
    }
    final link = _link.text.trim();
    if (link.isEmpty) return 'Add a link for the button';
    return safeNoticeButton(b) == null
        ? 'An in-app path (/more/resources) or an https:// link'
        : null;
  }

  bool get _valid =>
      _title.text.trim().isNotEmpty &&
      _titleError == null &&
      _bodyError == null &&
      _labelError == null &&
      _linkError == null;

  NoticeItem _draft() => NoticeItem(
    id: 'preview',
    title: _title.text.trim(),
    body: _body.text.trim(),
    dept: _dept,
    kind: _kind,
    prio: _prio,
    buttons: [if (safeNoticeButton(_typedButton) case final b?) b],
  );

  void _preview() {
    setState(() => _tried = true);
    if (_title.text.trim().isEmpty) return;
    showNoticePopup(context, notice: _draft(), track: false);
  }

  Future<void> _post() async {
    setState(() => _tried = true);
    if (!_valid) {
      _say('Fix the fields marked first.');
      return;
    }
    final to = _campus == _everyCampus ? _campuses : [_campus];
    final where =
        _campus == _everyCampus ? 'every campus' : campusName(_campus);
    final until = DateTime.now().add(Duration(days: _days));
    final ok = await confirmDialog(
      context,
      title: 'Post this notice?',
      body:
          'Students on $where (${_deptLabel(_dept)}) see it until '
          '${shortDay(until, year: true)}.',
      action: 'Post',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final done = <String>[];
    String? failed;
    final b = safeNoticeButton(_typedButton);
    for (final c in to) {
      try {
        await _store.post(
          c,
          title: _title.text,
          body: _body.text,
          dept: _dept,
          kind: _kind,
          prio: _prio,
          buttons: [if (b != null) b],
          days: _days,
        );
        done.add(campusName(c));
      } on Object catch (e) {
        failed = '${campusName(c)}: ${problem(e)}';
        break;
      }
    }
    if (done.isNotEmpty) {
      _didPost = true;
      TelemetryFunnels.noticePosted(
        kind: _kind.name,
        campusCount: done.length,
        sink: widget.sink,
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (failed == null) {
        _tried = false;
        for (final c in [_title, _body, _label, _link]) {
          c.clear();
        }
      }
    });
    _say(
      failed == null
          ? 'Posted to ${done.join(', ')}.'
          : '${done.isEmpty ? '' : 'Posted to ${done.join(', ')}. '}'
              'Not posted to $failed',
    );
    await _reload();
  }

  /// Whether this person may take [n] down: its author, or anyone who may
  /// post to its department (`noticeMoved` in 17_notices.rules).
  bool _mayRemove(NoticeItem n) =>
      (n.by.email.isNotEmpty &&
          n.by.email.toLowerCase() == _me.email.toLowerCase()) ||
      _me.may(
        Capability.postNotices,
        campus: _listCampus,
        scope: n.dept ?? 'all',
      );

  Future<void> _remove(NoticeItem n) async {
    final ok = await confirmDialog(
      context,
      title: 'Remove "${n.title}"?',
      body: 'Students stop seeing it at once. This is logged.',
      action: 'Remove',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _store.remove(_listCampus, n.id);
      if (mounted) _say('Removed.');
    } on Object catch (e) {
      if (mounted) _say(problem(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _reload();
  }

  Widget _posted() {
    final items = _items;
    if (_loadError != null) return Note('Could not load notices: $_loadError');
    if (items == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (items.isEmpty) return const Note('No notices up on this campus.');
    return RowGroup(
      children: [
        for (final n in items)
          CardRow(
            minHeight: 56,
            leading: TagBadge(_kindLabel(n.kind), tone: noticeKindTone(n.kind)),
            title: n.title,
            titleLines: 2,
            titleBadge:
                n.prio == NoticePriority.high
                    ? const CountBadge('HIGH', tone: CountTone.waiting)
                    : null,
            subtitle: [
              _deptLabel(n.dept ?? 'all'),
              if (n.by.name.isNotEmpty)
                n.by.name
              else if (n.by.email.isNotEmpty)
                n.by.email,
              if (n.until case final u?) 'until ${shortDay(u.toLocal())}',
            ].join(' · '),
            trailing:
                _mayRemove(n)
                    ? PillButton(
                      label: 'Remove',
                      onPressed: _busy ? null : () => _remove(n),
                    )
                    : null,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final targets = _targets;
    final depts = noticeDepts(_reach, _campus);
    final fieldStyle = appFieldStyle(p);
    void changed(String _) => setState(() {});
    return PageFrame(
      header: const PageHeader(eyebrow: 'CONTROLS · NOTICES', title: 'Notices'),
      bottom: BottomAction(
        child: PrimaryButton(
          label: _busy ? 'Posting…' : 'Post notice',
          onPressed: _busy || targets.isEmpty ? null : _post,
        ),
      ),
      children: [
        if (targets.isEmpty)
          const Note('You may not post notices.')
        else ...[
          const Note(
            'A notice pops up once for each student it is meant for, and '
            'stays in their notices until it ends.',
          ),
          const SectionLabel('To'),
          ChoicePills<String>(
            values: targets,
            selected: _campus,
            label: (c) => c == _everyCampus ? 'All campuses' : campusName(c),
            onSelected:
                (c) => setState(() {
                  _campus = c;
                  final ds = noticeDepts(_reach, c);
                  if (!ds.contains(_dept)) _dept = ds.firstOrNull ?? 'all';
                  if (c != _everyCampus && c != _listCampus) {
                    _listCampus = c;
                    _reload();
                  }
                }),
          ),
          const SizedBox(height: Space.sm),
          ChoicePills<String>(
            values: depts,
            selected: _dept,
            label: _deptLabel,
            onSelected: (d) => setState(() => _dept = d),
          ),
          const SectionLabel('Notice'),
          AppTextField(
            controller: _title,
            label: 'Title',
            hint: 'Timetable is out',
            labelAbove: true,
            suffix: '${_title.text.trim().length}/$noticeTitleMax',
            error: _titleError,
            onChanged: changed,
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _body,
            maxLength: noticeBodyMax,
            minLines: 3,
            maxLines: 8,
            onChanged: changed,
            style: fieldStyle,
            cursorColor: p.text,
            decoration: appFieldDecoration(
              p,
              label: 'Message',
              hint: 'What students should know',
            ).copyWith(errorText: _bodyError),
          ),
          const SectionLabel('Kind'),
          ChoicePills<NoticeKind>(
            values: _kinds,
            selected: _kind,
            label: _kindLabel,
            equal: true,
            onSelected: (k) => setState(() => _kind = k),
          ),
          const SectionLabel('Priority'),
          ChoicePills<NoticePriority>(
            values: NoticePriority.values,
            selected: _prio,
            label: (v) => v == NoticePriority.high ? 'High' : 'Normal',
            equal: true,
            onSelected: (v) => setState(() => _prio = v),
          ),
          const SectionLabel('Shown for'),
          ChoicePills<int>(
            values: [for (final (d, _) in noticeDurations) d],
            selected: _days,
            label: (d) => noticeDurations.firstWhere((x) => x.$1 == d).$2,
            equal: true,
            onSelected: (d) => setState(() => _days = d),
          ),
          const SectionLabel('Button · optional'),
          AppTextField(
            controller: _label,
            label: 'Button label',
            hint: 'Open timetable',
            labelAbove: true,
            suffix: '${_label.text.trim().length}/$noticeButtonLabelMax',
            error: _labelError,
            onChanged: changed,
          ),
          const SizedBox(height: Space.md),
          AppTextField(
            controller: _link,
            label: 'Button link',
            hint: '/calendar or https://…',
            labelAbove: true,
            error: _linkError,
            onChanged: changed,
          ),
          const SizedBox(height: Space.md),
          Align(
            alignment: Alignment.centerLeft,
            child: PillButton(label: 'Preview', onPressed: _preview),
          ),
          const SectionLabel('Up now'),
          if (_campus == _everyCampus) ...[
            ChoicePills<String>(
              values: _campuses,
              selected: _listCampus,
              label: campusName,
              equal: true,
              onSelected:
                  (c) => setState(() {
                    _listCampus = c;
                    _reload();
                  }),
            ),
            const SizedBox(height: Space.sm),
          ],
          _posted(),
        ],
      ],
    );
  }
}

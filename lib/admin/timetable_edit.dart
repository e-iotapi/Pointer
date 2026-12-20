/// Controls › Timetable › Edit the live semester (docs/topics/05_ui_and_routing.md): fix a
/// section's days, time, room or instructor, or add or remove a section. Edits stay in a
/// `TimetableDraft` (memory only) until Publish, which is one audited batch that rewrites only the
/// chunks that changed (`TimetablePublisher`). Whole courses are the owner script's.
library;

import 'package:cgpa_calculator/admin/timetable_upload.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/roles/roles.dart' show campusName;
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timetable/manual_row.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable_draft.dart';
import 'package:cgpa_calculator/core/timetable/timetable_publisher.dart';
import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/choice_pills.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/stat_card.dart';
import 'package:flutter/material.dart';

/// What the page calls to publish an edit; the default is `TimetablePublisher(roleStore!)`.
typedef TtPublishEdits =
    Future<int> Function({
      required String campus,
      required String sem,
      required Map<String, dynamic> doc,
      required List<Map<String, dynamic>> chunks,
      required List<Map<String, dynamic>> live,
      required int editedSections,
    });

Future<int> _publishEditsAsMe({
  required String campus,
  required String sem,
  required Map<String, dynamic> doc,
  required List<Map<String, dynamic>> chunks,
  required List<Map<String, dynamic>> live,
  required int editedSections,
}) => TimetablePublisher(roleStore!).publish(
  campus: campus,
  sem: sem,
  doc: doc,
  chunks: chunks,
  live: live,
  editedSections: editedSections,
);

const _showMax = 40;

String _hm(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

/// `L1 · Mon Wed · 09:00–09:50`.
String _when(Map s) {
  final slots = (s['slots'] as List? ?? const []).cast<Map>();
  final days =
      {for (final d in slots) (d['d'] as num).toInt()}.toList()..sort();
  final t =
      slots.isEmpty
          ? ''
          : ' · ${_hm((slots.first['s'] as num).toInt())}–${_hm((slots.first['e'] as num).toInt())}';
  return '${s['ty']}${s['no']} · ${days.map((d) => dayNames[d - 1]).join(' ')}$t';
}

/// `/admin/timetable/edit?campus=goa&sem=2026-1`. [store], [tool] and [publish] are Firestore,
/// the re-pack bridge and the batch write; tests pass doubles.
class TimetableEdit extends StatefulWidget {
  const TimetableEdit({
    super.key,
    required this.campus,
    required this.sem,
    this.store,
    this.tool,
    this.publish = _publishEditsAsMe,
  });
  final String campus, sem;
  final TimetableAdminStore? store;
  final TimetableTool? tool;
  final TtPublishEdits publish;

  @override
  State<TimetableEdit> createState() => _TimetableEditState();
}

class _TimetableEditState extends State<TimetableEdit> {
  late final _tool = widget.tool ?? TimetableTool();
  final _search = TextEditingController();
  TimetableDraft? _draft;
  Object? _loadError;
  String? _msg, _publishError, _open;
  bool _changedOnly = false, _publishing = false, _done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _draft?.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final s = widget.store ?? TimetableAdminStore(roleStore!.db);
      final live = await s.live(widget.campus);
      if (live?.sem != widget.sem) {
        throw const TtReadError('Only the live semester can be edited.');
      }
      final r = await s.read(widget.campus, widget.sem);
      if (r == null) throw const TtReadError('This semester is not published.');
      if (!mounted) return;
      setState(
        () => _draft = TimetableDraft(r.meta, r.chunks)..addListener(_changed),
      );
    } on Object catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  void _changed() => setState(() {});

  Future<bool> _leave() async {
    final d = _draft;
    if (d == null || d.count == 0 || _done) return true;
    return confirmDialog(
      context,
      title: 'Leave without publishing?',
      body:
          '${d.count} unpublished ${d.count == 1 ? 'change is' : 'changes are'} not saved and will be lost.',
      action: 'Leave',
      danger: true,
    );
  }

  Future<void> _sheet({
    required String course,
    required ManualRow initial,
    required String heading,
    required String action,
    String? secondary,
    String? note,
    (String, int)? old,
  }) async {
    final d = _draft!;
    final r = await showModalBottomSheet<({ManualRow? row})>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => FixRowSheet(
            courses: d.courses,
            initial: initial,
            heading: heading,
            action: action,
            secondary: secondary,
            note: note,
            lockCourse: true,
            strict: true,
          ),
    );
    if (r == null || !mounted) return;
    setState(() => _msg = null);
    try {
      if (r.row == null) {
        d.remove(course, old!.$1, old.$2);
      } else {
        d.save(r.row!, old: old);
      }
    } on StateError catch (e) {
      setState(() => _msg = e.message);
    }
  }

  Future<void> _editSection(String id, Map<String, dynamic> s) => _sheet(
    course: id,
    initial: _draft!.rowOf(id, s),
    heading: 'Edit ${s['ty']}${s['no']} · $id',
    action: 'Save to draft',
    secondary: _draft!.canRemove(id) ? 'Remove this section' : null,
    note:
        TimetableDraft.mixedTimes(s)
            ? 'This section has different times on different days. Saving gives every day the time shown.'
            : null,
    old: (s['ty'] as String, (s['no'] as num).toInt()),
  );

  Future<void> _addSection(String id, Map<String, dynamic> c) {
    final nos = [
      for (final s in (c['sec'] as List).cast<Map>())
        if (s['ty'] == 'L') (s['no'] as num).toInt(),
    ];
    return _sheet(
      course: id,
      initial: ManualRow(
        course: id,
        title: c['t'] as String? ?? '',
        type: 'L',
        no: (nos.isEmpty ? 0 : nos.reduce((a, b) => a > b ? a : b)) + 1,
        days: const [],
        start: 540,
        end: 590,
      ),
      heading: 'Add a section · $id',
      action: 'Add to draft',
    );
  }

  Future<void> _publish() async {
    final d = _draft!;
    final df = d.diff;
    final name = campusName(widget.campus);
    final ok = await confirmDialog(
      context,
      title:
          'Publish ${d.count} ${d.count == 1 ? 'change' : 'changes'} to $name students?',
      body:
          '${df.changed} changed, ${df.added} added, ${df.removed} removed. '
          'Students get them the next time they open the app.',
      action: 'Publish',
    );
    if (!ok || !mounted) return;
    setState(() {
      _publishing = true;
      _publishError = null;
    });
    try {
      var chunks = d.chunks;
      if (!chunksFit(chunks)) {
        chunks = await _tool.pack(d.allCourses);
        if (!chunksFit(chunks) || chunks.length > ttMaxChunks) {
          throw const TtReadError(
            'The timetable is too big to store with these changes.',
          );
        }
      }
      await widget.publish(
        campus: widget.campus,
        sem: widget.sem,
        doc: d.meta,
        chunks: chunks,
        live: d.published,
        editedSections: d.count,
      );
      if (mounted) {
        setState(() {
          _publishing = false;
          _done = true;
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _publishing = false;
          _publishError = e is TtReadError ? e.message : problem(e);
        });
      }
    }
  }

  List<Widget> _list(TimetableDraft d) {
    final q = _search.text.trim().toLowerCase();
    final all = d.courses;
    final ids = [
      for (final id in all.keys.toList()..sort())
        if (!_changedOnly || _anyChanged(d, id, all[id]!))
          if (q.isEmpty ||
              id.toLowerCase().contains(q) ||
              '${all[id]!['t']}'.toLowerCase().contains(q))
            id,
    ];
    if (ids.isEmpty) {
      return [
        Note(_changedOnly ? 'Nothing changed yet.' : 'No course matches.'),
      ];
    }
    final shown = ids.take(_showMax).toList();
    return [
      AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, id) in shown.indexed) ...[
              if (i > 0) const CardDivider(),
              CardRow(
                title: id,
                subtitle: '${all[id]!['t']}',
                trailing: Icon(
                  _open == id ? Icons.expand_less : Icons.expand_more,
                ),
                onTap: () => setState(() => _open = _open == id ? null : id),
              ),
              if (_open == id || (_changedOnly && _anyChanged(d, id, all[id]!)))
                ..._sections(d, id, all[id]!),
            ],
          ],
        ),
      ),
      if (ids.length > shown.length)
        Note('Showing ${shown.length} of ${ids.length}. Search to narrow.'),
    ];
  }

  bool _anyChanged(TimetableDraft d, String id, Map c) =>
      d.removedIn(id).isNotEmpty ||
      [
        for (final s in (c['sec'] as List).cast<Map>())
          d.changed(id, s['ty'] as String, (s['no'] as num).toInt()),
      ].contains(true);

  Future<void> _undoRemove(TimetableDraft d, String id, Map s) async {
    final ok = await confirmDialog(
      context,
      title: 'Undo remove?',
      body: '${_when(s)} goes back into the draft.',
      action: 'Undo remove',
    );
    if (ok && mounted) {
      d.restore(id, s['ty'] as String, (s['no'] as num).toInt());
    }
  }

  List<Widget> _sections(TimetableDraft d, String id, Map<String, dynamic> c) =>
      [
        for (final s in (c['sec'] as List).cast<Map<String, dynamic>>())
          if (!_changedOnly ||
              d.changed(id, s['ty'] as String, (s['no'] as num).toInt())) ...[
            const CardDivider(),
            CardRow(
              title: _when(s),
              subtitle: [
                s['room'] == null ? 'no room' : 'Room ${s['room']}',
                if ((s['prof'] as List?)?.isNotEmpty ?? false)
                  (s['prof'] as List).join(', '),
              ].join(' · '),
              titleLines: 2,
              trailing:
                  d.changed(id, s['ty'] as String, (s['no'] as num).toInt())
                      ? const CountBadge('EDITED', tone: CountTone.on)
                      : null,
              onTap: () => _editSection(id, s),
            ),
          ],
        if (_changedOnly)
          for (final s in d.removedIn(id)) ...[
            const CardDivider(),
            CardRow(
              title: _when(s),
              subtitle: 'Tap to undo remove',
              titleLines: 2,
              trailing: const CountBadge('REMOVED', tone: CountTone.neutral),
              onTap: () => _undoRemove(d, id, s),
            ),
          ],
        if (!_changedOnly) ...[
          const CardDivider(),
          CardRow(title: '+ Add a section', onTap: () => _addSection(id, c)),
        ],
      ];

  @override
  Widget build(BuildContext context) {
    final name = campusName(widget.campus);
    final d = _draft;
    final n = d?.count ?? 0;
    return PopScope(
      canPop: n == 0 || _done,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _leave()) nav.pop();
      },
      child: PageFrame(
        header: PageHeader(
          eyebrow: '$name · ${semLabel(widget.sem)} · live',
          title: _done ? 'Published' : 'Edit timetable',
        ),
        bottom:
            _done
                ? BottomAction(
                  child: PrimaryButton(
                    label: 'Back to Timetable',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                )
                : n == 0
                ? null
                : BottomAction(
                  caption:
                      '$n unpublished ${n == 1 ? 'change' : 'changes'}. Students still see the live version.',
                  child: PrimaryButton(
                    label:
                        _publishing
                            ? 'Publishing…'
                            : _publishError != null
                            ? 'Retry'
                            : 'Publish',
                    onPressed: _publishing ? null : _publish,
                  ),
                ),
        children: [
          if (_loadError != null) ...[
            Notice(
              text: TextSpan(
                text:
                    _loadError is TtReadError
                        ? (_loadError as TtReadError).message
                        : problem(_loadError!),
              ),
              warning: true,
            ),
            const SizedBox(height: Space.sm),
            OutlinedButton(onPressed: _load, child: const Text('Try again')),
          ] else if (d == null)
            const Padding(
              padding: EdgeInsets.all(Space.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_done)
            Notice(
              text: TextSpan(
                text:
                    '$name timetable published. Students get it next time they open the app.',
              ),
            )
          else ...[
            SearchBox(
              controller: _search,
              hint: 'Find a course by code or title',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.sm),
            ChoicePills<bool>(
              values: const [false, true],
              selected: _changedOnly,
              label: (v) => v ? 'Changed by me · $n' : 'All courses',
              equal: true,
              onSelected: (v) => setState(() => _changedOnly = v),
            ),
            if (n > 0) ...[
              const SizedBox(height: Space.sm),
              StatCard(
                label: 'Unpublished changes',
                value:
                    '${d.diff.changed} changed · ${d.diff.added} added · ${d.diff.removed} removed',
              ),
            ],
            if (_msg != null) ...[
              const SizedBox(height: Space.sm),
              Notice(text: TextSpan(text: _msg), warning: true),
            ],
            if (_publishError != null) ...[
              const SizedBox(height: Space.sm),
              Notice(text: TextSpan(text: _publishError), warning: true),
            ],
            const SizedBox(height: Space.sm),
            ..._list(d),
          ],
        ],
      ),
    );
  }
}

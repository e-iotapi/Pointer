/// Controls › Timetable › Upload a new semester (docs/topics/05_ui_and_routing.md): three steps,
/// Upload, Check, Publish. The PDF is read in the browser; nothing is stored until Publish, which
/// is one audited batch (`TimetablePublisher`). Rows the reader could not parse are listed with
/// their raw text; the admin enters each by hand or skips it, and Publish waits until every one
/// is done.
library;

import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/platform/browser.dart' show pickPdfText;
import 'package:cgpa_calculator/core/roles/roles.dart' show campusName;
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timetable/manual_row.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable_draft.dart';
import 'package:cgpa_calculator/core/timetable/timetable_publisher.dart';
import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';
import 'package:cgpa_calculator/shared/sheets/pick_sheet.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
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
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/shared/widgets/stat_card.dart';
import 'package:flutter/material.dart';

/// What the page calls to publish; the default is `TimetablePublisher(roleStore!)`.
typedef TtPublish =
    Future<int> Function({
      required String campus,
      required String sem,
      required Map<String, dynamic> doc,
      required List<Map<String, dynamic>> chunks,
      List<Map<String, dynamic>>? live,
    });

Future<int> _publishAsMe({
  required String campus,
  required String sem,
  required Map<String, dynamic> doc,
  required List<Map<String, dynamic>> chunks,
  List<Map<String, dynamic>>? live,
}) => TimetablePublisher(
  roleStore!,
).publish(campus: campus, sem: sem, doc: doc, chunks: chunks, live: live);

/// `/admin/timetable/upload?campus=goa`. [read], [tool], [store] and [publish] are the browser
/// bridge, the PDF reader, Firestore and the batch write; tests pass doubles.
class TimetableUpload extends StatefulWidget {
  const TimetableUpload({
    super.key,
    required this.campus,
    this.read = pickPdfText,
    this.tool,
    this.store,
    this.publish = _publishAsMe,
    this.today,
  });
  final String campus;
  final Future<String?> Function() read;
  final TimetableTool? tool;
  final TimetableAdminStore? store;
  final TtPublish publish;
  final DateTime? today;

  @override
  State<TimetableUpload> createState() => _TimetableUploadState();
}

class _TimetableUploadState extends State<TimetableUpload> {
  late final _tool = widget.tool ?? TimetableTool();
  late final _today = widget.today ?? DateTime.now();
  late String _sem =
      _today.month >= 8 ? '${_today.year}-2' : '${_today.year}-1';
  final _extra = <String>{};
  String? _items;
  bool _reading = false, _checking = false, _publishing = false, _done = false;
  String? _error, _publishError;
  TtExtract? _ex;
  List<Map<String, dynamic>>? _liveChunks;

  /// The uploaded sections, editable before Publish (memory only); the checks, the diff and
  /// Publish follow it after each edit.
  TimetableDraft? _draft;
  Map<String, dynamic>? _liveDoc;
  Set<String> _catalogIds = {};
  List<TtCheck> _checks = const [];
  Map<String, int> _diff = const {};
  bool _canPublish = false;
  String? _open;

  /// Warnings whose items are sections an admin can fix here.
  static const _sectionChecks = {
    'clash',
    'norooms',
    'notimes',
    'times',
    'conflicts',
  };

  /// Index into `_ex.unparsed` to the row entered; null is a deliberate skip.
  final _fixed = <int, ManualRow?>{};

  List<String> get _sems {
    final y = _today.year;
    final all = {'$y-1', '$y-2', '${y + 1}-1', '${y + 1}-2', _sem, ..._extra};
    return all.toList()..sort();
  }

  int get _pending => (_ex?.unparsed.length ?? 0) - _fixed.length;

  Future<void> _choose() async {
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final text = await widget.read();
      if (!mounted) return;
      if (text == null) return setState(() => _reading = false);
      final found = await _tool.semOf(text);
      if (!mounted) return;
      setState(() {
        _items = text;
        _reading = false;
        if (found != null) {
          _extra.add(found);
          _sem = found;
        }
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _reading = false;
          _error = 'Could not read that PDF. $e';
        });
      }
    }
  }

  Future<void> _pickSem() async {
    final r = await pickSheet<String>(
      context,
      title: 'Semester',
      options: [for (final s in _sems) (s, semLabel(s))],
      selected: _sem,
    );
    if (r != null) setState(() => _sem = r.value);
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final store = widget.store ?? TimetableAdminStore(roleStore!.db);
      final live = await store.live(widget.campus);
      Map<String, dynamic>? liveDoc;
      List<Map<String, dynamic>>? liveChunks;
      if (live != null) {
        final r = await store.read(widget.campus, live.sem);
        if (r != null) {
          liveDoc = {
            ...r.meta,
            'courses': {
              for (final c in r.chunks)
                ...((c['courses'] as Map?)?.cast<String, Object?>() ??
                    const {}),
            },
          }..remove('publishedAt');
          if (live.sem == _sem) liveChunks = r.chunks;
        }
      }
      final ids = {
        if (catalogLoaded)
          for (final m in catalog.master) m.id,
      };
      final ex = await _tool.extract(
        _items!,
        campus: widget.campus,
        sem: _sem,
        live: liveDoc,
        catalogIds: ids,
      );
      if (!mounted) return;
      setState(() {
        _ex = ex;
        _liveDoc = liveDoc;
        _catalogIds = ids;
        _checks = ex.checks;
        _diff = ex.diff;
        _canPublish = ex.canPublish;
        _open = null;
        _draft = TimetableDraft({
          for (final e in ex.doc.entries)
            if (e.key != 'courses') e.key: e.value,
        }, ex.chunks);
        _liveChunks = liveChunks;
        _fixed.clear();
        _checking = false;
        _publishError = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _checking = false;
          _error =
              e is TtReadError
                  ? 'Could not read that PDF. ${e.message}'
                  : problem(e);
        });
      }
    }
  }

  Future<void> _fix(int i) async {
    final ex = _ex!;
    final r = await showModalBottomSheet<({ManualRow? row})>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => FixRowSheet(
            fix: ex.unparsed[i],
            courses: mergeRows(_draft!.allCourses, [
              for (final e in _fixed.entries)
                if (e.value != null && e.key != i) e.value!,
            ]),
            initial: _fixed[i],
          ),
    );
    if (r != null && mounted) setState(() => _fixed[i] = r.row);
  }

  /// Opens one uploaded section (`'CS F111|L1'`) in the sheet; a save or removal goes to the
  /// draft and the checks run again.
  Future<void> _editSection(String key) async {
    final d = _draft!;
    final at = key.indexOf('|');
    final id = key.substring(0, at), ty = key[at + 1];
    final no = int.parse(key.substring(at + 2));
    final sec = [
      for (final s in (d.courses[id]?['sec'] as List? ?? const []))
        if ((s as Map)['ty'] == ty && s['no'] == no) s,
    ];
    if (sec.isEmpty) return;
    final r = await showModalBottomSheet<({ManualRow? row})>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => FixRowSheet(
            courses: d.courses,
            initial: d.rowOf(id, sec.first),
            heading: 'Fix $ty$no · $id',
            action: 'Save to draft',
            secondary: d.canRemove(id) ? 'Remove this section' : null,
            lockCourse: true,
            strict: true,
            note:
                TimetableDraft.mixedTimes(sec.first)
                    ? 'This section has different times on different days. Saving gives every day the time shown.'
                    : null,
          ),
    );
    if (r == null || !mounted) return;
    try {
      if (r.row == null) {
        d.remove(id, ty, no);
      } else {
        d.save(r.row!, old: (ty, no));
      }
      final re = await _tool.recheck(
        {..._ex!.doc, 'courses': d.allCourses},
        campus: widget.campus,
        sem: _sem,
        from: _ex!,
        live: _liveDoc,
        catalogIds: _catalogIds,
      );
      if (!mounted) return;
      setState(() {
        _checks = re.checks;
        _diff = re.diff;
        _canPublish = re.canPublish;
        _publishError = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => _publishError = e is StateError ? e.message : problem(e),
        );
      }
    }
  }

  Future<void> _publish() async {
    final ex = _ex!;
    final entered = [
      for (final r in _fixed.values)
        if (r != null) r,
    ];
    final name = campusName(widget.campus);
    final ok = await confirmDialog(
      context,
      title: 'Replace the live timetable for $name students?',
      body:
          'They get the new timetable the next time they open the app.'
          '${ex.unparsed.isEmpty ? '' : ' ${entered.length} unreadable ${entered.length == 1 ? 'row was' : 'rows were'} entered by hand and ${_fixed.length - entered.length} skipped; skipped rows are not in the timetable.'}',
      action: 'Publish',
    );
    if (!ok || !mounted) return;
    setState(() {
      _publishing = true;
      _publishError = null;
    });
    try {
      var chunks = ex.chunks;
      if (entered.isNotEmpty || _draft!.count > 0) {
        chunks = await _tool.pack(mergeRows(_draft!.allCourses, entered));
        if (!chunksFit(chunks) || chunks.length > ttMaxChunks) {
          throw const TtReadError(
            'The timetable is too big to store with those rows. Skip some of them.',
          );
        }
      }
      await widget.publish(
        campus: widget.campus,
        sem: _sem,
        doc: ex.doc,
        chunks: chunks,
        live: _liveChunks,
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

  @override
  Widget build(BuildContext context) {
    final name = campusName(widget.campus);
    final step = _done ? 3 : (_ex == null ? 1 : 2);
    return PageFrame(
      header: PageHeader(
        eyebrow: '${name.toUpperCase()} · STEP $step OF 3',
        title: switch (step) {
          1 => 'Upload',
          2 => 'Preview and check',
          _ => 'Published',
        },
        onBack:
            step == 2 && !_publishing ? () => setState(() => _ex = null) : null,
      ),
      bottom: switch (step) {
        1 => BottomAction(
          child: PrimaryButton(
            label: _checking ? 'Checking…' : 'Check file',
            onPressed: _items == null || _checking || _reading ? null : _check,
          ),
        ),
        2 => BottomAction(
          child: Row(
            children: [
              Expanded(
                child: PillButton(
                  label: 'Back',
                  expand: true,
                  onPressed:
                      _publishing ? null : () => setState(() => _ex = null),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                flex: 2,
                child: PrimaryButton(
                  label:
                      _publishing
                          ? 'Publishing…'
                          : _publishError != null
                          ? 'Retry'
                          : 'Publish to $name',
                  onPressed:
                      _canPublish && _pending == 0 && !_publishing
                          ? _publish
                          : null,
                ),
              ),
            ],
          ),
        ),
        _ => BottomAction(
          child: PrimaryButton(
            label: 'Back to Timetable',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      },
      children: switch (step) {
        1 => _upload(name),
        2 => _check2(name),
        _ => [
          Notice(
            text: TextSpan(
              text:
                  '$name timetable published. Students get it next time they open the app.',
            ),
          ),
        ],
      },
    );
  }

  List<Widget> _upload(String name) => [
    const SectionLabel('Semester'),
    SelectRow(text: semLabel(_sem), onTap: _pickSem),
    const SectionLabel('Campus'),
    SelectRow(text: name, onTap: null),
    const SizedBox(height: Space.md),
    AppCard(
      padding: EdgeInsets.zero,
      child: CardRow(
        leading: const Icon(Icons.picture_as_pdf_outlined),
        title:
            _reading
                ? 'Reading…'
                : _items == null
                ? 'Choose the timetable PDF'
                : 'PDF read',
        subtitle:
            _items == null
                ? 'Reading a 50-page file takes a few seconds'
                : 'Tap to choose a different file',
        trailing:
            _reading
                ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : null,
        onTap: _reading || _checking ? null : _choose,
      ),
    ),
    if (_error != null) ...[
      const SizedBox(height: Space.sm),
      Notice(text: TextSpan(text: _error), warning: true),
    ],
    const Note(
      'The file is read in your browser and never leaves it. Nothing is '
      'published yet; next you see a check of what is in the file.',
    ),
  ];

  static const _maxListed = 30;

  bool _fixable(TtCheck c) =>
      c.level == 'warn' && _sectionChecks.contains(c.id) && c.items.isNotEmpty;

  String _sectionLine(String key) {
    final at = key.indexOf('|');
    for (final s
        in (_draft!.courses[key.substring(0, at)]?['sec'] as List? ??
            const [])) {
      if ('${(s as Map)['ty']}${s['no']}' == key.substring(at + 1)) {
        final sl = (s['slots'] as List).cast<Map>();
        return [
          if (sl.isEmpty) 'no time' else '${sl.length} slot(s)',
          (s['room'] as String?) ?? 'no room',
        ].join(' · ');
      }
    }
    return '';
  }

  List<Widget> _check2(String name) {
    final ex = _ex!;
    final d = _diff;
    final hasLive = _liveChunks != null || d.values.any((v) => v != 0);
    final shown = [
      for (final c in _checks)
        if (c.level != 'fix') c,
    ];
    return [
      StatCard(
        hero: true,
        label: hasLive ? 'Compared with the live timetable' : 'This timetable',
        value:
            '${ex.stats['sections'] ?? 0} sections · +${d['added'] ?? 0} new · '
            '−${d['removed'] ?? 0} removed · ${d['changed'] ?? 0} changed',
      ),
      const SectionLabel('Checks'),
      AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, c) in shown.indexed) ...[
              if (i > 0) const CardDivider(),
              if (c.level == 'error')
                Padding(
                  padding: const EdgeInsets.all(Space.sm),
                  child: Notice(
                    warning: true,
                    text: TextSpan(
                      children: [
                        TextSpan(text: c.title),
                        if (c.detail.isNotEmpty)
                          TextSpan(text: '\n${c.detail.join('\n')}'),
                      ],
                    ),
                  ),
                )
              else ...[
                CardRow(
                  title: c.title,
                  titleLines: 2,
                  subtitle: c.detail.isEmpty ? null : c.detail.join(', '),
                  trailing:
                      c.level == 'warn'
                          ? const CountBadge('WARN')
                          : const CountBadge('OK', tone: CountTone.neutral),
                  onTap:
                      _fixable(c) && !_publishing
                          ? () => setState(
                            () => _open = _open == c.id ? null : c.id,
                          )
                          : null,
                ),
                if (_open == c.id && _fixable(c))
                  for (final k in c.items.take(_maxListed)) ...[
                    const CardDivider(),
                    CardRow(
                      title: k.replaceFirst('|', ' · '),
                      subtitle: _sectionLine(k),
                      trailing: const CountBadge('FIX'),
                      onTap: _publishing ? null : () => _editSection(k),
                    ),
                  ],
              ],
            ],
          ],
        ),
      ),
      if (_checks.any(_fixable))
        const Note(
          'Tap a warning, then a section, to fix it before publishing.',
        ),
      if (ex.unparsed.isNotEmpty) ...[
        SectionLabel(
          _pending == 0
              ? 'Unreadable rows · all done'
              : 'Unreadable rows · $_pending left',
        ),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, u) in ex.unparsed.indexed) ...[
                if (i > 0) const CardDivider(),
                CardRow(
                  title: u.text.isEmpty ? '(empty line)' : u.text,
                  titleLines: 2,
                  subtitle: 'Page ${u.page} · line ${u.line} · ${u.why}',
                  trailing: switch (_fixed.containsKey(i)) {
                    false => const CountBadge('FIX'),
                    true when _fixed[i] == null => const CountBadge(
                      'SKIPPED',
                      tone: CountTone.neutral,
                    ),
                    _ => const CountBadge('ENTERED', tone: CountTone.on),
                  },
                  onTap: _publishing ? null : () => _fix(i),
                ),
              ],
            ],
          ),
        ),
        const Note(
          'Tap a row to type it in, or skip it. Publish waits until each one is done. '
          'These rows are shown here only; nothing about them is stored.',
        ),
      ],
      if (_publishError != null) ...[
        const SizedBox(height: Space.sm),
        Notice(text: TextSpan(text: _publishError), warning: true),
      ],
    ];
  }
}

/// The sheet for one unreadable row: the raw text and why, then the fields a parsed section has.
///
/// The edit screen reuses it for a live section: [fix] is null, [lockCourse] fixes the course,
/// [secondary] is the second button (null hides it) and [strict] bounds times to 06:00 to 22:00.
class FixRowSheet extends StatefulWidget {
  const FixRowSheet({
    super.key,
    this.fix,
    required this.courses,
    this.initial,
    this.heading = 'Enter this row',
    this.action = 'Add this row',
    this.secondary = 'Skip this row',
    this.lockCourse = false,
    this.strict = false,
    this.note,
  });
  final TtFix? fix;
  final String heading, action;
  final String? secondary, note;
  final bool lockCourse, strict;

  /// The extracted courses, to know a course's title when the row adds a section to it.
  final Map<String, dynamic> courses;
  final ManualRow? initial;

  @override
  State<FixRowSheet> createState() => _FixRowSheetState();
}

class _FixRowSheetState extends State<FixRowSheet> {
  late final _i = widget.initial;
  late final _course = TextEditingController(text: _i?.course);
  late final _title = TextEditingController(text: _i?.title);
  late final _no = TextEditingController(text: _i?.no.toString());
  late final _start = TextEditingController(text: _clock(_i?.start));
  late final _end = TextEditingController(text: _clock(_i?.end));
  late final _room = TextEditingController(text: _i?.room);
  late final _prof = TextEditingController(text: _i?.prof);
  late String _type = _i?.type ?? 'L';
  late final _days = {...?_i?.days};
  String? _error;

  static String _clock(int? m) =>
      m == null
          ? ''
          : '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    for (final c in [_course, _title, _no, _start, _end, _room, _prof]) {
      c.dispose();
    }
    super.dispose();
  }

  void _add() {
    final id = _course.text.trim().toUpperCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final known = (widget.courses[id] as Map?)?['t'] as String?;
    final title = _title.text.trim().isEmpty ? known : _title.text.trim();
    final no = int.tryParse(_no.text.trim());
    final s = parseClock(_start.text), e = parseClock(_end.text);
    final err =
        id.isEmpty
            ? 'Enter the course, such as CS F111.'
            : title == null
            ? 'This course is new: give it a title.'
            : no == null || no < 1
            ? 'Enter the section number.'
            : _days.isEmpty
            ? 'Pick at least one day.'
            : s == null || e == null || e <= s
            ? 'Enter the start and end times, such as 09:00 and 09:50.'
            : widget.strict && (s < 360 || e > 1320)
            ? 'Times run from 06:00 to 22:00.'
            : null;
    if (err != null) return setState(() => _error = err);
    Navigator.of(context).pop((
      row: ManualRow(
        course: id,
        title: title!,
        type: _type,
        no: no!,
        days: _days.toList()..sort(),
        start: s!,
        end: e!,
        room: _room.text.trim(),
        prof: _prof.text.trim(),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final f = widget.fix;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        MediaQuery.viewInsetsOf(context).bottom + Space.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.heading, style: TypeScale.title),
          const SizedBox(height: Space.sm),
          if (f != null)
            SizedBox(
              width: double.infinity,
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.text.isEmpty ? '(empty line)' : f.text,
                      style: TypeScale.caption.copyWith(color: p.text),
                    ),
                    Text(
                      'Page ${f.page} · line ${f.line} · ${f.why}',
                      style: TypeScale.caption.copyWith(color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          if (widget.note != null) Note(widget.note!),
          const SizedBox(height: Space.sm),
          if (widget.lockCourse)
            Text(
              '${_course.text} · ${(widget.courses[_course.text] as Map?)?['t'] ?? ''}',
              style: TypeScale.body.copyWith(color: p.text),
            )
          else ...[
            AppTextField(controller: _course, label: 'Course', hint: 'CS F111'),
            const SizedBox(height: Space.sm),
            AppTextField(
              controller: _title,
              label: 'Course title',
              hint: 'Only for a course not in the file',
            ),
          ],
          const SizedBox(height: Space.sm),
          ChoicePills<String>(
            values: const ['L', 'T', 'P'],
            selected: _type,
            label:
                (v) => switch (v) {
                  'L' => 'Lecture',
                  'T' => 'Tutorial',
                  _ => 'Practical',
                },
            equal: true,
            onSelected: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: Space.sm),
          AppTextField(controller: _no, label: 'Section number', hint: '1'),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var d = 1; d <= 6; d++)
                PillButton(
                  label: dayNames[d - 1],
                  selected: _days.contains(d),
                  onPressed:
                      () => setState(
                        () =>
                            _days.contains(d) ? _days.remove(d) : _days.add(d),
                      ),
                ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: _start,
                  label: 'Start',
                  hint: '09:00',
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: AppTextField(
                  controller: _end,
                  label: 'End',
                  hint: '09:50',
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          AppTextField(controller: _room, label: 'Room', hint: 'F102'),
          const SizedBox(height: Space.sm),
          AppTextField(
            controller: _prof,
            label: 'Instructor',
            hint: 'Instructor in charge',
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.sm),
            Text(_error!, style: TypeScale.caption.copyWith(color: p.behind)),
          ],
          const SizedBox(height: Space.md),
          PrimaryButton(label: widget.action, onPressed: _add),
          if (widget.secondary != null) ...[
            const SizedBox(height: Space.xs),
            TextButton(
              onPressed: () => Navigator.of(context).pop((row: null)),
              child: Text(widget.secondary!),
            ),
          ],
        ],
      ),
    );
  }
}

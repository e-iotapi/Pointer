/// Past semesters: a student's list of the campus's earlier timetables and a read-only view
/// of one (docs/topics/05_ui_and_routing.md). The admin Timetable page opens the same view.
/// Reads straight from Firestore only when opened, then saves the result (shared cache).
library;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timetable/timetable.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:flutter/material.dart';

const _months = [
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

String _day(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// A small muted line.
class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, Space.sm, 4, 0),
    child: Text(
      text,
      style: AppStyle.of(
        context,
      ).text.caption.copyWith(color: AppPalette.of(context).textMuted),
    ),
  );
}

const _loadFailed = "Couldn't load this. Try again.";

const _days = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

String _hm(int m) => '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';

/// `L1 · Mon Wed Fri 9:00-9:50 · F102 · A Name`.
String sectionLine(TtSection s) {
  final byTime = <String, List<String>>{};
  for (final sl in s.slots) {
    byTime.putIfAbsent('${_hm(sl.s)}-${_hm(sl.e)}', () => []).add(_days[sl.d]);
  }
  return [
    '${s.ty}${s.no}',
    if (byTime.isEmpty)
      'No time'
    else
      for (final e in byTime.entries) '${e.value.join(' ')} ${e.key}',
    if (s.room != null) s.room!,
    if (s.prof.isNotEmpty) s.prof.join(', '),
  ].join(' · ');
}

TimetableAdminStore? _defaultStore() {
  final r = roleStore;
  return r == null ? null : TimetableAdminStore(r.db);
}

/// A student's list of earlier semesters of [campus] (the live one left out).
class PastSemestersPage extends StatefulWidget {
  const PastSemestersPage({
    super.key,
    required this.campus,
    this.liveSem,
    this.store,
    this.onOpen,
  });
  final String campus;
  final String? liveSem;
  final TimetableAdminStore? store;

  /// Where a row goes; defaults to pushing the view.
  final void Function(BuildContext, String campus, String sem)? onOpen;

  @override
  State<PastSemestersPage> createState() => _PastSemestersPageState();
}

class _PastSemestersPageState extends State<PastSemestersPage> {
  late final String _campus = widget.campus;
  List<TtSemInfo>? _list;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final s = widget.store ?? _defaultStore();
      final all = await s!.pastSemesters(_campus);
      if (mounted) {
        setState(
          () =>
              _list = [
                for (final x in all)
                  if (x.sem != widget.liveSem) x,
              ],
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return PageFrame(
      header: PageHeader(
        eyebrow: 'AT · ${_campus.toUpperCase()}',
        title: 'Past semesters',
      ),
      children: [
        if (_error != null) ...[
          Notice(text: TextSpan(text: _loadFailed), warning: true),
          const SizedBox(height: Space.sm),
          OutlinedButton(onPressed: _load, child: const Text('Try again')),
        ] else if (list == null)
          const Padding(
            padding: EdgeInsets.all(Space.xxl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (list.isEmpty)
          const _Note('No earlier semesters are published for this campus.')
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, s) in list.indexed) ...[
                  if (i > 0) const CardDivider(),
                  CardRow(
                    title: semLabel(s.sem),
                    subtitle: 'Published ${_day(s.publishedAt)}',
                    onTap:
                        () =>
                            widget.onOpen != null
                                ? widget.onOpen!(context, _campus, s.sem)
                                : Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder:
                                        (_) => TimetableView(
                                          campus: _campus,
                                          sem: s.sem,
                                          store: widget.store,
                                        ),
                                  ),
                                ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// One published semester, read-only: a search over its courses, each opening to its sections.
class TimetableView extends StatefulWidget {
  const TimetableView({
    super.key,
    required this.campus,
    required this.sem,
    this.live = false,
    this.fresh = false,
    this.store,
  });
  final String campus, sem;

  /// The live semester (no "Read-only" note for it: students read it in the Calendar).
  final bool live;

  /// Read again now instead of using the saved copy (the admin page).
  final bool fresh;
  final TimetableAdminStore? store;

  @override
  State<TimetableView> createState() => _TimetableViewState();
}

class _TimetableViewState extends State<TimetableView> {
  final _q = TextEditingController();
  final _open = <String>{};
  Timetable? _tt;
  Object? _error;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _loaded = false;
    });
    try {
      final s = widget.store ?? _defaultStore();
      _tt = await s!.semester(widget.campus, widget.sem, fresh: widget.fresh);
    } on Object catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final t = _tt;
    final words = _q.text.trim();
    final courses =
        t == null
            ? const <TtCourse>[]
            : words.isEmpty
            ? (t.courses.values.toList()..sort((a, b) => a.id.compareTo(b.id)))
                .take(60)
                .toList()
            : t.search(words);
    return PageFrame(
      header: PageHeader(
        eyebrow: '${campusName(widget.campus).toUpperCase()} · TIMETABLE',
        title: semLabel(widget.sem),
      ),
      children: [
        if (!widget.live)
          const _Note('Read-only. This is an earlier semester.'),
        const SizedBox(height: Space.sm),
        if (_error != null) ...[
          Notice(text: TextSpan(text: _loadFailed), warning: true),
          const SizedBox(height: Space.sm),
          OutlinedButton(onPressed: _load, child: const Text('Try again')),
        ] else if (!_loaded)
          const Padding(
            padding: EdgeInsets.all(Space.xxl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (t == null)
          const _Note('This semester could not be found.')
        else ...[
          SearchBox(
            controller: _q,
            hint: 'Course id or title',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.sm),
          if (courses.isEmpty)
            const _Note('No course matches.')
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, c) in courses.indexed) ...[
                    if (i > 0) const CardDivider(),
                    CardRow(
                      title: '${c.id} · ${c.title}',
                      titleLines: 2,
                      subtitle:
                          '${c.sections.length} section${c.sections.length == 1 ? '' : 's'}',
                      trailing: Icon(
                        _open.contains(c.id)
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: p.textMuted,
                      ),
                      onTap:
                          () => setState(
                            () =>
                                _open.contains(c.id)
                                    ? _open.remove(c.id)
                                    : _open.add(c.id),
                          ),
                    ),
                    if (_open.contains(c.id))
                      for (final s in c.sections)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            28,
                            0,
                            15,
                            Space.sm,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              sectionLine(s),
                              style: AppStyle.of(
                                context,
                              ).text.caption.copyWith(color: p.textMuted),
                            ),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          if (words.isEmpty && t.courses.length > 60)
            const _Note('Search to find any of the other courses.'),
        ],
      ],
    );
  }
}

/// Controls › Timetable (docs/topics/05_ui_and_routing.md): a campus's live semester and its
/// older ones. Semesters are listed with `where('campus','==',campus)` on the meta docs.
library;

import 'package:cgpa_calculator/admin/timetable_edit.dart';
import 'package:cgpa_calculator/admin/timetable_upload.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/shared/widgets/timetable_view.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:cgpa_calculator/admin/views/admin_timetable_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_timetable_view_model.g.dart';

class TimetableHome extends StatefulWidget {
  const TimetableHome({super.key, required this.campus, this.store});
  final String campus;
  final TimetableAdminStore? store;

  @override
  State<TimetableHome> createState() => _TimetableHomeState();
}

class _TimetableHomeState extends State<TimetableHome> {
  late String _campus = widget.campus;
  TtLive? _live;
  List<TtSemInfo>? _sems;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = _campus;
    setState(() {
      _error = null;
      _sems = null;
    });
    try {
      final s = widget.store ?? TimetableAdminStore(roleStore!.db);
      final live = await s.live(c);
      final sems = await s.semesters(c);
      if (mounted && c == _campus) {
        setState(() {
          _live = live;
          _sems = sems;
        });
      }
    } on Object catch (e) {
      if (mounted && c == _campus) setState(() => _error = e);
    }
  }

  String _sub(TtSemInfo s) =>
      '${campusName(_campus)} · v${s.marker} · ${shortDay(DateTime.fromMillisecondsSinceEpoch(s.publishedAt), year: true)}';

  void _view(String sem, {bool live = false}) => openRoute(
    context,
    Routes.adminTimetableView(_campus, sem, live: live),
    () => TimetableViewPage(
      campus: _campus,
      sem: sem,
      live: live,
      store: widget.store,
    ),
  );

  Future<void> _edit(String sem) async {
    await openRoute(
      context,
      Routes.adminTimetableEdit(_campus, sem),
      () => TimetableEdit(campus: _campus, sem: sem, store: widget.store),
    );
    if (mounted) _load();
  }

  Future<void> _upload() async {
    await openRoute(
      context,
      Routes.adminTimetableUpload(_campus),
      () => TimetableUpload(campus: _campus, store: widget.store),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final sems = _sems;
    final liveSem = _live?.sem;
    final liveInfo = sems?.where((s) => s.sem == liveSem).firstOrNull;
    final old = [
      for (final s in sems ?? const <TtSemInfo>[])
        if (s.sem != liveSem) s,
    ];
    return PageFrame(
      header: AdminTimetableView(
        state: AdminTimetableData(eyebrow: 'AT · ${_campus.toUpperCase()}'),
        actions: const AdminTimetableActions(),
      ),
      children: [
        if (effectiveRoles.owner)
          CampusPills(
            campus: _campus,
            onSelected: (c) {
              _campus = c;
              _load();
            },
          )
        else
          SectionLabel(campusName(_campus)),
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Notice(text: TextSpan(text: problem(_error!)), warning: true),
          const SizedBox(height: Space.sm),
          OutlinedButton(onPressed: _load, child: const Text('Try again')),
        ] else if (sems == null)
          const Padding(
            padding: EdgeInsets.all(Space.xxl),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          const SectionLabel('Published now'),
          if (liveInfo == null)
            Note('Nothing published yet for ${campusName(_campus)}.')
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  CardRow(
                    title: semLabel(liveInfo.sem),
                    subtitle: _sub(liveInfo),
                    trailing: const CountBadge('LIVE', tone: CountTone.on),
                    onTap: () => _view(liveInfo.sem, live: true),
                  ),
                  const CardDivider(),
                  CardRow(
                    title: 'Edit',
                    subtitle: 'Fix a section or add one, then publish',
                    onTap: () => _edit(liveInfo.sem),
                  ),
                ],
              ),
            ),
          if (old.isNotEmpty) ...[
            const SectionLabel('Older semesters'),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, s) in old.indexed) ...[
                    if (i > 0) const CardDivider(),
                    CardRow(
                      title: semLabel(s.sem),
                      subtitle: _sub(s),
                      trailing: const CountBadge(
                        'OLD',
                        tone: CountTone.neutral,
                      ),
                      onTap: () => _view(s.sem),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: Space.sm),
          AppCard(
            padding: EdgeInsets.zero,
            child: CardRow(
              title: '+ Upload a new semester',
              subtitle: 'Read a PDF, check it, publish it',
              onTap: _upload,
            ),
          ),
        ],
      ],
    );
  }
}

/// `/admin/timetable/view?campus=goa&sem=2025-2`: one semester, read-only.
class TimetableViewPage extends StatelessWidget {
  const TimetableViewPage({
    super.key,
    required this.campus,
    required this.sem,
    this.live = false,
    this.store,
  });
  final String campus, sem;
  final bool live;
  final TimetableAdminStore? store;

  @override
  Widget build(BuildContext context) => TimetableView(
    campus: campus,
    sem: sem,
    live: live,
    fresh: true,
    store: store,
  );
}

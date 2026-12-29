import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/admin/bulk_resources.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/row_group.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:cgpa_calculator/shared/widgets/amber_pill.dart';
import 'package:cgpa_calculator/shared/widgets/ink_card.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/shared/sheets/link_row.dart';
import 'package:cgpa_calculator/shared/sheets/link_sheet.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/sliver_row_group.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/admin/dept_resources_data.dart';
import 'package:flutter/material.dart';

part 'dept_resources_tabs.dart';

ResourceStore get _store => resourceStore!;

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));

String _lastKey(String what, String campus, String dept, String? course) =>
    'last|$what|${roleStore!.me}|$campus|$dept|$course';

/// Boards `DeptResources` and `DeptResourcesReported`: the department's
/// links, its courses' links, and every open report (§16.3 fix 17). A CR
/// opens it filtered to their course.
class DeptResources extends StatefulWidget {
  const DeptResources({
    super.key,
    required this.campus,
    required this.dept,
    this.course,
    this.initialTab = 0,
  });

  final String campus, dept;

  /// A CR's view: their course's links and reports only.
  final String? course;
  final int initialTab;

  @override
  State<DeptResources> createState() => _DeptResourcesState();
}

class _DeptResourcesState extends State<DeptResources> {
  late int _tab = widget.initialTab;
  int _loads = 0;

  Future<ResourcesData> _load() async {
    final links = await _store.department(widget.campus, widget.dept);
    final c = widget.course;
    final flags =
        c == null
            ? await _store.flags(widget.campus, widget.dept)
            : await _store.courseFlags(widget.campus, c);
    // A report can outlive its link (removed, or moved departments); drop
    // it here so every count on this screen agrees with what is listed
    // (BUG-13: "Reported 4" over a list of 1).
    final ids = {for (final r in links) r.id};
    return (
      links: links,
      flags: [
        for (final f in flags)
          if (ids.contains(f.resourceId)) f,
      ],
    );
  }

  void _reload() => setState(() => _loads++);

  /// True while the data on screen is the saved copy: every write waits.
  bool _saved = false;

  VoidCallback? _w(VoidCallback f) => _saved ? null : f;

  /// Saves a one-tap change to [r]; a refusal is said, not swallowed.
  Future<void> _change(Resource r, Resource next, String summary) async {
    try {
      await _store.update(r, next, summary);
    } catch (e) {
      if (mounted) _say(context, problem(e));
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final course = widget.course;
    return Loaded<ResourcesData>(
      cacheKey: 'dept-resources|${widget.campus}|${widget.dept}|${widget.course}',
      key: ValueKey(_loads),
      load: remembered(
        _lastKey('dept-resources', widget.campus, widget.dept, widget.course),
        _load,
        encodeResourcesData,
      ),
      peek:
          () => peekCache<ResourcesData>(
            _lastKey('dept-resources', widget.campus, widget.dept, widget.course),
            decodeResourcesData,
          ),
      // Last list: the actions wait for the fresh one.
      gated: (context, data, _, saved) {
        _saved = saved;
        final dept = departmentList(data.links);
        final reported = data.flags.length;
        final tabs = [
          if (course == null) 'Dept ${dept.length}',
          if (course == null) 'By course',
          'Reported${reported == 0 ? '' : ' $reported'}',
        ];
        final tab = _tab.clamp(0, tabs.length - 1);
        final reportedTab = tab == tabs.length - 1;
        return PageFrame(
          header: PageHeader(
            eyebrow:
                '${campusName(widget.campus).toUpperCase()} · '
                '${course ?? widget.dept}',
            title: 'Resources',
            actions: [
              if (course == null &&
                  myRoles.value.may(
                    Capability.departmentResources,
                    campus: widget.campus,
                    scope: widget.dept,
                  ))
                CircleIconButton(
                  icon: Icons.playlist_add_rounded,
                  tooltip: 'Bulk add links',
                  size: 44,
                  onPressed: _w(() async {
                    await openRoute(
                      context,
                      Routes.deptResourcesBulk(widget.campus, widget.dept),
                      () => BulkResourcesPage(
                        campus: widget.campus,
                        dept: widget.dept,
                      ),
                    );
                    _reload();
                  }),
                ),
            ],
          ),
          bottom:
              course == null && tab == 0
                  ? BottomAction(
                    child: PrimaryButton(
                      label: 'Add a link',
                      icon: Icons.add_rounded,
                      onPressed: _w(() async {
                        if (await editLink(
                          context,
                          campus: widget.campus,
                          dept: widget.dept,
                          department: data.links,
                        )) {
                          _reload();
                        }
                      }),
                    ),
                  )
                  : null,
          children: [
            _Tabs(
              tabs: tabs,
              selected: tab,
              reported: reported > 0,
              onSelected: (i) => setState(() => _tab = i),
            ),
            const SizedBox(height: Space.md),
            if (reportedTab)
              ..._reported(context, data)
            else if (tab == 0)
              ..._dept(context, data, dept)
            else
              ..._byCourse(context, data),
          ],
        );
      },
    );
  }

  List<Widget> _dept(BuildContext context, ResourcesData data, List<Resource> dept) => [
    SliverRowGroup(
      count: dept.length,
      row: (context, i) {
        final r = dept[i];
        return _RolledUp(
          on: r.rolledUp,
          child: LinkRow(
            r: r,
            tag: r.rolledUp ? 'ROLLED UP' : null,
            onTap: _w(() async {
              if (await editLink(
                context,
                campus: widget.campus,
                dept: widget.dept,
                department: data.links,
                existing: r,
              )) {
                _reload();
              }
            }),
            trailing:
                r.rolledUp
                    ? TextLink(
                      'Unpin',
                      onTap: _w(
                        () => _change(
                          r,
                          r.copyWith(pinnedToDepartment: false),
                          'Unpinned “${r.title}” from ${widget.dept}',
                        ),
                      ),
                    )
                    : IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      onPressed: _w(
                        () => _change(
                          r,
                          r.copyWith(removed: true),
                          'Removed “${r.title}” from ${widget.dept}',
                        ),
                      ),
                    ),
          ),
        );
      },
    ),
    if (dept.isEmpty) const Note('No department links yet.'),
    const SizedBox(height: Space.md),
    const _RollupCard(),
  ];

  List<Widget> _byCourse(BuildContext context, ResourcesData data) {
    final byCourse = linksByCourse(data.links);
    final ids = byCourse.keys.toList()..sort();
    return [
      for (final id in ids) ...[
        SectionLabel(id),
        RowGroup(
          children: [
            for (final r in byCourse[id]!)
              LinkRow(
                r: r,
                tag: r.isCourse ? null : 'IN DEPT',
                onTap: _w(() async {
                  if (await editLink(
                    context,
                    campus: widget.campus,
                    dept: widget.dept,
                    department: data.links,
                    existing: r,
                  )) {
                    _reload();
                  }
                }),
              ),
          ],
        ),
      ],
      if (ids.isEmpty) const Note('No course links yet.'),
    ];
  }

  List<Widget> _reported(BuildContext context, ResourcesData data) {
    final byId = {for (final r in data.links) r.id: r};
    final t = AppPalette.of(context).noticeTone;
    return [
      if (data.flags.isNotEmpty) ...[
        AppCard(
          color: t.fill,
          child: Text(
            '${data.flags.length} LINK${data.flags.length == 1 ? '' : 'S'} '
            'REPORTED · '
            '${widget.course ?? 'DEPARTMENT AND ROLLED-UP COURSE LINKS'}',
            style: TypeScale.label.copyWith(
              color: t.text,
              letterSpacing: 1,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
      ],
      for (final f in data.flags)
        if (byId[f.resourceId] case final r?) ...[
          AppCard(
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinkRow(r: r, showAdder: false),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${f.top.label} · ${f.count} report${f.count == 1 ? '' : 's'}'
                        '${r.fromCourse == null ? '' : ' · from ${r.fromCourse}'}',
                        style: TypeScale.caption.copyWith(
                          fontWeight: FontWeight.w700,
                          color: t.text,
                        ),
                      ),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          PillButton(
                            label: 'Fix the link',
                            selected: true,
                            height: 34,
                            onPressed: _w(() async {
                              if (await editLink(
                                context,
                                campus: widget.campus,
                                dept: widget.dept,
                                department: data.links,
                                existing: r,
                                actingFor: widget.course,
                                fixing: true,
                              )) {
                                _reload();
                              }
                            }),
                          ),
                          AmberPill(
                            'It works · dismiss',
                            onTap: _w(() async {
                              try {
                                await _store.dismiss(f, r.title);
                                _reload();
                              } catch (e) {
                                if (context.mounted) _say(context, problem(e));
                              }
                            }),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.sm),
        ],
      if (data.flags.isEmpty) const Note('Nothing reported.'),
      Note(
        'A link stays up until someone here fixes it or dismisses the report. '
        'Fix the link edits it in place and closes its reports; It works '
        'dismisses them. Both are logged.'
        '${widget.course == null ? ' A CR sees this tab with their own '
                'course\'s reports only.' : ''}',
      ),
    ];
  }
}

/// `CrHome`'s course resources: the course's links, Add, Pick from the
/// department, and one pulsing amber row while any is reported.
class CourseResources extends StatefulWidget {
  const CourseResources({
    super.key,
    required this.campus,
    required this.courseId,
  });
  final String campus, courseId;

  @override
  State<CourseResources> createState() => _CourseResourcesState();
}

class _CourseResourcesState extends State<CourseResources> {
  int _loads = 0;
  String get _dept => deptOf(widget.courseId);

  Future<ResourcesData> _load() async => (
    links: await _store.department(widget.campus, _dept),
    flags: await _store.courseFlags(widget.campus, widget.courseId),
  );

  Future<void> _pick(List<Resource> links) async {
    final choices = [
      for (final r in departmentList(links))
        if (!r.courseIds.contains(widget.courseId)) r,
    ];
    final r = await showModalBottomSheet<Resource>(
      context: context,
      builder:
          (context) => ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.all(Space.lg),
                child: Text('Pick from department resources'),
              ),
              for (final r in choices)
                LinkRow(r: r, onTap: () => Navigator.pop(context, r)),
              if (choices.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(Space.lg),
                  child: Text('Nothing else in the department yet.'),
                ),
            ],
          ),
    );
    if (r == null) return;
    try {
      await _store.update(
        r,
        r.copyWith(courseIds: [...r.courseIds, widget.courseId]),
        'Linked “${r.title}” to ${widget.courseId}',
        actingFor: widget.courseId,
      );
      setState(() => _loads++);
    } catch (e) {
      if (mounted) _say(context, problem(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Loaded<ResourcesData>(
      cacheKey: 'course-resources|${widget.campus}|$_dept|${widget.courseId}',
      key: ValueKey(_loads),
      load: remembered(
        _lastKey('course-resources', widget.campus, _dept, widget.courseId),
        _load,
        encodeResourcesData,
      ),
      peek:
          () => peekCache<ResourcesData>(
            _lastKey('course-resources', widget.campus, _dept, widget.courseId),
            decodeResourcesData,
          ),
      // Last list: the actions wait for the fresh one.
      gated: (context, data, _, saved) {
        VoidCallback? w(VoidCallback f) => saved ? null : f;
        final mine = courseList(data.links, widget.courseId);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: SectionLabel('Course resources')),
                TextLink(
                  'Add',
                  onTap: w(() async {
                    if (await editLink(
                      context,
                      campus: widget.campus,
                      dept: _dept,
                      department: data.links,
                      course: widget.courseId,
                      actingFor: widget.courseId,
                    )) {
                      setState(() => _loads++);
                    }
                  }),
                ),
              ],
            ),
            if (data.flags.isNotEmpty)
              AppCard(
                color: p.noticeTone.fill,
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder:
                          (_) => DeptResources(
                            campus: widget.campus,
                            dept: _dept,
                            course: widget.courseId,
                            initialTab: 2,
                          ),
                    ),
                  );
                  setState(() => _loads++);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: PulsingTab(
                        label:
                            '${data.flags.length} LINK'
                            '${data.flags.length == 1 ? '' : 'S'} REPORTED',
                        active: true,
                      ),
                    ),
                    Text(
                      'Open',
                      style: TypeScale.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: p.noticeTone.text,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: p.noticeTone.text,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: Space.xs),
            RowGroup(
              children: [
                for (final r in mine)
                  LinkRow(
                    r: r,
                    tag: r.isCourse ? null : 'IN DEPT',
                    onTap:
                        !saved &&
                                r.isCourse &&
                                r.fromCourse == widget.courseId
                            ? () async {
                              if (await editLink(
                                context,
                                campus: widget.campus,
                                dept: _dept,
                                department: data.links,
                                existing: r,
                                actingFor: widget.courseId,
                              )) {
                                setState(() => _loads++);
                              }
                            }
                            : null,
                  ),
              ],
            ),
            if (mine.isEmpty) const Note('No links for this course yet.'),
            const SizedBox(height: Space.sm),
            DashedOutline(
              color: p.textMuted,
              radius: 22,
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: w(() => _pick(data.links)),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.playlist_add_rounded,
                          size: 18,
                          color: p.text,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Pick from department resources',
                            style: TypeScale.body.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/admin/bulk_upload.dart';
import 'package:cgpa_calculator/admin/claim_course_page.dart';
import 'package:cgpa_calculator/admin/maintain.dart';
import 'package:cgpa_calculator/admin/open_as.dart';
import 'package:cgpa_calculator/admin/professors.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cgpa_calculator/admin/views/admin_course_tools_view.g.dart';
import 'package:cgpa_calculator/admin/views/admin_course_tools_view_model.g.dart';

/// Board `Rl_CourseTools`: Controls › Course tools. Campus pills, then the
/// department and course screens a president or CR uses, professor merge and
/// the JSON bulk upload. Nothing here sets Open as; saves are the signed-in
/// person's and logged with their name.
class CourseToolsPage extends StatefulWidget {
  const CourseToolsPage({super.key});

  @override
  State<CourseToolsPage> createState() => _CourseToolsPageState();
}

/// The first campus [caps] reach by name, else the viewed one.
String firstReachedCampus(List<Capability> caps) =>
    [
      for (final c in caps)
        for (final r in myRoles.value.reach(c))
          if (r.campus != 'all') r.campus,
    ].firstOrNull ??
    viewCampus() ??
    'goa';

class _CourseToolsPageState extends State<CourseToolsPage> {
  String _campus = firstReachedCampus(courseToolsCaps);

  void _push(String location, Widget page) =>
      openRoute(context, location, () => page);

  @override
  Widget build(BuildContext context) {
    final me = myRoles.value;
    bool can(List<Capability> caps) => caps.any((c) => me.reach(c).isNotEmpty);
    // Owner, admin or a campus-wide custom role: every department.
    bool wide(List<Capability> caps) => caps.any(
      (c) => me.reach(c).any(
        (r) => r.campus == 'all' || (r.dept == null && r.course == null),
      ),
    );
    // The one concrete place [caps] reach, or null.
    (String, String)? one(List<Capability> caps, String? Function(Reach) of) {
      if (me.owner || me.admin || wide(caps)) return null;
      final all = {
        for (final c in caps)
          for (final r in me.reach(c))
            if (of(r) case final String x) (r.campus, x),
      };
      return all.length == 1 ? all.first : null;
    }

    const deptCaps = [
      Capability.courseStructures,
      Capability.bulkUpload,
      Capability.degreeRequirements,
      Capability.departmentResources,
      Capability.professors,
    ];
    const courseCaps = [
      Capability.courseStructures,
      Capability.averages,
      Capability.courseResources,
    ];
    final claimer =
        can(const [Capability.claimElectives]) &&
        (me.owner ||
            wide(const [Capability.claimElectives]) ||
            me.presidencies.any((g) => !g.secretary && g.scope != genDept));
    // A CR's course-only reach does not open a department.
    final deptRow = deptCaps.any(
      (c) => me.reach(c).any((r) => r.course == null),
    );
    final rows = [
      if (deptRow)
        CardRow(
          leading: IconTile(Icons.account_tree_outlined),
          title: 'By department',
          subtitle:
              'Courses & schemes, degree requirements, professors, '
              'resources',
          titleLines: 2,
          minHeight: 58,
          onTap: () {
            final d = one(deptCaps, (r) => r.dept);
            d != null
                ? context.push(Routes.dept(d.$1, d.$2))
                : _push(
                  Routes.courseToolsDept(_campus),
                  ViewAsDeptPage(tools: true, campus: _campus),
                );
          },
        ),
      if (can(courseCaps))
        CardRow(
          leading: IconTile(Icons.menu_book_outlined),
          title: 'By course',
          subtitle: 'Structure, averages and resources for one course',
          minHeight: 58,
          onTap: () {
            final c = one(courseCaps, (r) => r.course);
            c != null
                ? context.push(Routes.crCourse(c.$1, c.$2))
                : _push(
                  Routes.courseToolsCourse(_campus),
                  ViewAsCoursePage(tools: true, campus: _campus),
                );
          },
        ),
      if (claimer)
        CardRow(
          leading: IconTile(Icons.open_in_full_rounded),
          title: 'Claim a course',
          subtitle: 'Take a core course over from Electives',
          minHeight: 58,
          onTap:
              () => _push(
                Routes.courseToolsClaim(_campus),
                ClaimCoursePage(campus: _campus),
              ),
        ),
      if (can(const [Capability.mergeProfessors]))
        CardRow(
          leading: IconTile(Icons.merge_type_rounded),
          title: 'Merge professors',
          subtitle: 'Two entries for one person',
          minHeight: 58,
          onTap:
              () => _push(
                Routes.courseToolsMerge(_campus),
                ProfessorMerge(campus: _campus),
              ),
        ),
      if (can(const [Capability.bulkUpload]))
        CardRow(
          leading: IconTile(Icons.upload_file_rounded),
          title: 'Bulk upload',
          subtitle: 'Eval schemes from a JSON file',
          minHeight: 58,
          onTap:
              () => _push(
                Routes.courseToolsUpload(_campus),
                BulkUploadDropPage(campus: _campus),
              ),
        ),
    ];
    return PageFrame(
      header: const AdminCourseToolsView(
        state: AdminCourseToolsData(),
        actions: AdminCourseToolsActions(),
      ),
      children: [
        if (me.owner)
          CampusPills(
            campus: _campus,
            onSelected: (c) => setState(() => _campus = c),
          )
        else
          SectionLabel(campusName(_campus)),
        const SizedBox(height: Space.sm),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) const CardDivider(),
                r,
              ],
            ],
          ),
        ),
        const Note(
          'By department opens the same department screen a president uses, '
          'without its Reviews tile; By course opens the CR\'s course screen. '
          'Saves are yours and logged with your name.',
        ),
        const Note(
          'Someone with a custom role sees only the rows their role allows, '
          'for the department or campus the role covers.',
        ),
      ],
    );
  }
}

/// The file or paste drop zone for [campus], then the preview page.
class BulkUploadDropPage extends StatelessWidget {
  const BulkUploadDropPage({super.key, required this.campus});
  final String campus;

  @override
  Widget build(BuildContext context) {
    Future<void> upload(String? source) async {
      if (source == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BulkUploadPage(campus: campus, source: source),
        ),
      );
    }

    return PageFrame(
      header: PageHeader(
        eyebrow: 'COURSE TOOLS · ${campusName(campus).toUpperCase()}',
        title: 'Bulk upload',
      ),
      children: [
        DropZone(
          onFile:
              () async => upload(await pickTextFile('.json,application/json')),
          onPaste:
              () async => upload(
                await pasteJson(context, '{"schema":"pointer.eval.v1", …}'),
              ),
        ),
        const SizedBox(height: Space.sm),
        const UploadCard(),
      ],
    );
  }
}

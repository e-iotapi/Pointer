import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/roles/activity_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/contacts.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/shared/sheets/link_sheet.dart';
import 'package:cgpa_calculator/features/resources/resource_course_controller.dart';
import 'package:cgpa_calculator/features/resources/resources_common.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/shared/sheets/link_row.dart';
import 'package:cgpa_calculator/core/catalog/course_labels.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/sheets/campus_prompt.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/outlined_pill.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/features/resources/views/res_course_view.g.dart';
import 'package:cgpa_calculator/features/resources/views/res_course_view_model.g.dart';
import 'package:flutter/material.dart';

/// Board `ResourceCourse`: one course's links, its CR's contact pills and
/// Add a link for staff.
class ResourceCoursePage extends StatefulWidget {
  const ResourceCoursePage({super.key, required this.courseId});
  final String courseId;

  @override
  State<ResourceCoursePage> createState() => _ResourceCoursePageState();
}

class _ResourceCoursePageState extends State<ResourceCoursePage> {
  late final _c = ResourceCourseController(widget.courseId);

  String get _dept => _c.dept;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final campus = viewCampus();
    final id = widget.courseId;
    final header = ResCourseView(
      state: ResCourseData(
        eyebrow: id.toUpperCase(),
        title: courseTitle(id).isEmpty ? id : courseTitle(id),
      ),
      actions: const ResCourseActions(),
    );
    if (resourceStore == null || campus == null) {
      return PageFrame(
        header: header,
        children: [
          if (roleStore == null)
            const Note('Sign in with your BITS account to see resources.')
          else
            campusPrompt(context),
        ],
      );
    }
    final mayAdd = myRoles.value.may(
      Capability.courseResources,
      campus: campus,
      scope: id,
    );
    return Loaded<ResourceCourseData>(
      serverOnly: true,
      key: ValueKey(_c.loads),
      cacheKey: 'rescourse|$campus|$id',
      load: () => _c.load(campus),
      peek: () => _c.peek(campus),
      gated: (context, data, _, saved) {
        final mine = courseList(data.links, id);
        return PageFrame(
          header: header,
          bottom:
              mayAdd
                  ? BottomAction(
                    child: PrimaryButton(
                      label: 'Add a link',
                      icon: Icons.add_rounded,
                      // Last list: writes wait for the fresh one.
                      onPressed:
                          saved
                              ? null
                              : () async {
                                if (await editLink(
                                      context,
                                      campus: campus,
                                      dept: _dept,
                                      department: data.links,
                                      course: id,
                                      actingFor: id,
                                    ) &&
                                    mounted) {
                                  _c.reload();
                                }
                              },
                    ),
                  )
                  : null,
          children: [
            if (data.cr case final cr?)
              _CrContact(cr: cr, updated: data.updated),
            if (mine.isEmpty)
              const Note('No links for this course yet.')
            else
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, r) in mine.indexed) ...[
                      if (i > 0)
                        Divider(height: 1, indent: 15, color: p.divider),
                      LinkRow(
                        r: r,
                        tag: r.isCourse ? null : 'IN DEPT',
                        onTap: () => openResource(r),
                        onReport: () => reportLink(context, r),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The course's CR and the contact pills they chose to show.
class _CrContact extends StatelessWidget {
  const _CrContact({required this.cr, this.updated});
  final DirectoryEntry cr;
  final int? updated;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final pills = contactPills(cr);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'CR · ${cr.name}',
                  style: TypeScale.body.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (updated case final ms?)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 1,
                  children: [
                    Text(
                      'LAST UPDATED',
                      style: TypeScale.caption.copyWith(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: p.textMuted,
                      ),
                    ),
                    Text(
                      monthYear(ms),
                      style: TypeScale.caption.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (pills.isEmpty)
            Text(
              'Shares no contact details.',
              style: TypeScale.caption.copyWith(color: p.textMuted),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, uri) in pills)
                    OutlinedPill(label: label, onPressed: () => openUrl(uri)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

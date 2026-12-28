import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/select_row.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/reviews/gate.dart';
import 'package:cgpa_calculator/core/reviews/review.dart';
import 'package:cgpa_calculator/core/reviews/review_filter.dart';
import 'package:cgpa_calculator/core/reviews/review_stats.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews_controller.dart';
import 'package:cgpa_calculator/features/reviews/gate_ready.dart';
import 'package:cgpa_calculator/features/reviews/gate_ui.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/shared/sheets/pick_sheet.dart';
import 'package:cgpa_calculator/features/reviews/review_form.dart';
import 'package:cgpa_calculator/features/reviews/review_widgets.dart';
import 'package:cgpa_calculator/shared/sheets/say_review.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/features/reviews/views/rev_course_view.g.dart';
import 'package:cgpa_calculator/features/reviews/views/rev_course_view_model.g.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/sheets/campus_prompt.dart';
import 'package:flutter/material.dart';

/// Boards `CourseReviews`, `CourseReviewsNoMatch`: one course on the
/// student's campus, filtered by professor (by default whoever teaches it
/// now, §10.3), year, semester and text; the stats follow the filters.
class CourseReviewsPage extends StatefulWidget {
  const CourseReviewsPage({
    super.key,
    required this.courseId,
    this.professorId,
  });
  final String courseId;

  /// Opened from a professor: filtered to them rather than to whoever
  /// teaches it now.
  final String? professorId;

  @override
  State<CourseReviewsPage> createState() => _CourseReviewsPageState();
}

class _CourseReviewsPageState extends State<CourseReviewsPage> {
  late final _c = CourseReviewsController(
    widget.courseId,
    professorId: widget.professorId,
  );

  final _q = TextEditingController(), _yearText = TextEditingController();

  /// The year as typed: null when empty, [_yearBad] when not a year.
  String? get _year => validYear(_yearText.text);
  bool get _yearBad => _yearText.text.trim().isNotEmpty && _year == null;

  /// Changes a filter and starts the list over from its top.
  void _set(VoidCallback f) => setState(() {
    f();
    _c.visible = 10;
  });

  @override
  void dispose() {
    _q.dispose();
    _yearText.dispose();
    super.dispose();
  }

  Future<void> _write(Review? mine) async {
    final saved = await Navigator.of(context).push<bool>(
      reviewFormRoute(
        ReviewFormPage(courseId: widget.courseId, existing: mine),
        source: 'course_page',
      ),
    );
    if (saved == true) setState(() => _c.loads++);
  }

  Widget _resourcesButton() => CircleIconButton(
    icon: Icons.folder_open_rounded,
    tooltip: 'Course resources',
    onPressed: () => openRoute(context, Routes.resourceCourse(widget.courseId)),
  );

  @override
  Widget build(BuildContext context) {
    final title =
        catalog.master.where((m) => m.id == widget.courseId).firstOrNull?.title;
    if (roleStore == null || myCampus == null) {
      return PageFrame(
        header: PageHeader(eyebrow: widget.courseId, title: 'Reviews'),
        children: [
          if (roleStore != null)
            campusPrompt(context)
          else
            const Note('Sign in with your BITS account to read reviews.'),
        ],
      );
    }
    // The gate loads on open (no prefetch job): a spinner until it is known.
    return GateReady(
      campus: _c.campus,
      header: RevCourseView(
        state: RevCourseData(
          eyebrow: '${widget.courseId} · ${_c.campus.toUpperCase()}',
          title: title ?? widget.courseId,
          actions: _resourcesButton(),
        ),
        actions: const RevCourseActions(),
      ),
      builder: (context) => _body(context, title),
    );
  }

  Widget _body(BuildContext context, String? title) {
    // Locked: no reviews, no stats; the course's resources stay open.
    if (myGate(_c.campus) == GateState.locked) {
      return PageFrame(
        header: RevCourseView(
          state: RevCourseData(
            eyebrow: '${widget.courseId} · ${_c.campus.toUpperCase()}',
            title: title ?? widget.courseId,
            actions: _resourcesButton(),
          ),
          actions: const RevCourseActions(),
        ),
        children: [LockedReviews(onBack: () => setState(() => _c.loads++))],
      );
    }
    return Loaded<CourseMeta>(
      serverOnly: true,
      liveReload: false,
      frame:
          (body) => PageFrame(
            header: RevCourseView(
              state: RevCourseData(
                eyebrow: '${widget.courseId} · ${_c.campus.toUpperCase()}',
                title: title ?? widget.courseId,
                actions: _resourcesButton(),
              ),
              actions: const RevCourseActions(),
            ),
            children: [body],
          ),
      key: ValueKey(_c.loads),
      peek: _c.peek,
      load: _c.load,
      builder: (context, m, _) {
        final sel = m.taughtBy.where((x) => x.$1.id == _c.prof).firstOrNull;
        final yr = _year;
        final text = _q.text.trim();
        final filtered = _c.filtered(yr, text);
        final shown = applyQuery(
          _c.reviews,
          ReviewQuery(
            professorIds: sel == null ? const {} : sel.$1.allIds.toSet(),
            year: yr,
            sem: _c.sem,
            text: _q.text,
            sort:
                _c.order == null
                    ? ReviewSort.recent
                    : ReviewSort.values.byName(_c.order!.name),
          ),
          _c.names,
        );
        final years = ReviewFilter.yearsIn(_c.reviews);
        final took = tookIt(widget.courseId);
        final action =
            m.mine != null
                ? PrimaryButton(
                  label: 'Edit your review',
                  tall: true,
                  onPressed: () => _write(m.mine),
                )
                : PrimaryButton(
                  label: 'Review ${widget.courseId}',
                  icon: Icons.rate_review_outlined,
                  tall: true,
                  // A review carries the term from the student's grades.
                  onPressed:
                      took != null || reviewTerm(widget.courseId) != null
                          ? () => _write(null)
                          : () => ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Add ${widget.courseId} to your grades in the '
                                'semester you took it, then review it here.',
                              ),
                            ),
                          ),
                );
        return PageFrame(
          bottom: BottomAction(child: action),
          header: RevCourseView(
            state: RevCourseData(
              eyebrow: '${widget.courseId} · ${_c.campus.toUpperCase()}',
              title: title ?? widget.courseId,
              actions: _resourcesButton(),
            ),
            actions: const RevCourseActions(),
          ),
          children: [
            if (m.taughtBy.isNotEmpty) ...[
              const SectionLabel('Professor'),
              SelectRow(
                text:
                    sel == null
                        ? 'All professors'
                        : sel.$1.id == m.now
                        ? '${sel.$1.name} · now'
                        : sel.$1.name,
                onTap: () async {
                  final v = await pickSheet<String?>(
                    context,
                    title: 'Professor',
                    searchHint: 'Search a professor, even past ones',
                    selected: _c.prof,
                    options: [
                      (null, 'All professors'),
                      for (final x in m.taughtBy)
                        (
                          x.$1.id,
                          x.$1.id == m.now ? '${x.$1.name} · now' : x.$1.name,
                        ),
                    ],
                  );
                  if (v == null) return;
                  _set(() {
                    _c.prof = v.value;
                    _c.picked = true;
                  });
                },
              ),
              const SizedBox(height: Space.sm),
            ],
            SearchBox(
              controller: _q,
              hint: 'Search reviews',
              onChanged: (_) => _set(() {}),
            ),
            const SizedBox(height: Space.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _yearText,
                    label: 'Year',
                    hint: years.isEmpty ? '2023-24' : years.first,
                    dense: true,
                    error: _yearBad ? 'Use a year like 2023-24' : null,
                    onChanged: (_) => _set(() {}),
                  ),
                ),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: SelectRow(
                    text:
                        _c.sem == null
                            ? 'Any semester'
                            : semesterLabels[_c.sem]!,
                    placeholder: _c.sem == null,
                    onTap: () async {
                      final v = await pickSheet<String?>(
                        context,
                        title: 'Semester',
                        selected: _c.sem,
                        options: [
                          (null, 'Any semester'),
                          for (final e in semesterLabels.entries)
                            (e.key, e.value),
                        ],
                      );
                      if (v != null) _set(() => _c.sem = v.value);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            StatsCard(
              stats: ReviewFilter.statsOf(shown),
              summary: statsOf(
                shown,
                classes: [
                  for (final c
                      in reviewStore?.classAverages(
                            widget.courseId,
                            _c.campus,
                          ) ??
                          const <ClassAverage>[])
                    if (c.matches(yr, _c.sem)) c,
                ],
              ),
              note:
                  filtered
                      ? [
                        yr ?? 'All years',
                        if (_c.sem != null) semesterLabels[_c.sem],
                        '${shown.length} of ${_c.reviews.length} reviews',
                      ].join(' · ')
                      : null,
            ),
            const SizedBox(height: Space.sm),
            SortPills(
              value: _c.order,
              onAll: () => _set(() => _c.order = null),
              onChanged: (o) => _set(() => _c.order = o),
            ),
            const SizedBox(height: Space.sm),
            for (final r in shown.take(_c.visible)) ...[
              ReviewTile(
                r: r,
                professor: _c.names[r.professorId],
                showGrade: true,
                onHelpful:
                    r.id == m.mine?.id
                        ? null
                        : () async {
                          final ok = await reviewStore!.vote(r);
                          if (ok) {
                            final i = _c.reviews.indexWhere(
                              (x) => x.id == r.id,
                            );
                            if (i != -1) {
                              setState(
                                () =>
                                    _c.reviews[i] = r.withHelpful(
                                      r.helpful + 1,
                                    ),
                              );
                            }
                          }
                          if (!context.mounted) return;
                          sayReview(
                            context,
                            ok
                                ? 'Marked helpful.'
                                : 'You have already marked this one.',
                          );
                        },
                onReport:
                    r.id == m.mine?.id
                        ? null
                        : () async {
                          final ok = await reviewStore!.report(r);
                          if (!context.mounted) return;
                          sayReview(
                            context,
                            ok
                                ? 'Reported to the department. It stays up '
                                    'until someone looks.'
                                : 'You have already reported this one.',
                          );
                        },
              ),
              const SizedBox(height: Space.xs),
            ],
            if (_c.reviews.isNotEmpty && shown.isEmpty)
              const Note('No reviews match'),
            if (filtered && _c.reviews.isNotEmpty)
              TextButton(
                onPressed:
                    () => _set(() {
                      _q.clear();
                      _yearText.clear();
                      _c.clearFilters();
                    }),
                child: const Text('Clear filters'),
              ),
            if (_c.reviews.isEmpty)
              const Note(
                'No reviews here yet. A course taught by someone new starts '
                'a fresh set.',
              ),
            if (shown.length > _c.visible)
              TextButton(
                onPressed: () => setState(() => _c.visible += 10),
                child: const Text('More reviews'),
              ),
          ],
        );
      },
    );
  }
}

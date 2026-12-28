import 'dart:async';

import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/row_group.dart';
import 'package:cgpa_calculator/shared/widgets/nav_row.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/professors/professor.dart';
import 'package:cgpa_calculator/core/reviews/gate.dart';
import 'package:cgpa_calculator/core/reviews/review.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/catalog/course_labels.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/shared/sheets/contribute_prompt.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/features/reviews/gate_ready.dart';
import 'package:cgpa_calculator/features/reviews/gate_ui.dart';
import 'package:cgpa_calculator/core/reviews/review_store.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/core/reviews/mine_filter.dart';
import 'package:cgpa_calculator/shared/sheets/pick_sheet.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home_controller.dart';
import 'package:cgpa_calculator/features/reviews/professor_reviews.dart';
import 'package:cgpa_calculator/features/reviews/review_form.dart';
import 'package:cgpa_calculator/features/reviews/review_widgets.dart';
import 'package:cgpa_calculator/shared/widgets/stars.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/bottom_action.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/features/reviews/views/rev_home_view.g.dart';
import 'package:cgpa_calculator/features/reviews/views/rev_home_view_model.g.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/segmented.dart';
import 'package:cgpa_calculator/shared/sheets/campus_prompt.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:flutter/material.dart';

/// Boards `ReviewsSearch` and `YourReviews`: any course by code or name,
/// your courses this semester, the campus's most reviewed, and your own.
class ReviewsHome extends StatefulWidget {
  const ReviewsHome({super.key, this.yours = false});
  final bool yours;

  @override
  State<ReviewsHome> createState() => _ReviewsHomeState();
}

class _ReviewsHomeState extends State<ReviewsHome> {
  late final _c = ReviewsHomeController(yours: widget.yours);
  final _search = TextEditingController();
  final _mine = TextEditingController();
  final _searchT = SearchTelemetry('reviews');
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowContributePrompt(context, reviews: true);
    });
  }

  @override
  void dispose() {
    _searchT.done();
    _c.dispose();
    _debounce?.cancel();
    _search.dispose();
    _mine.dispose();
    super.dispose();
  }

  void _searchChanged(String campus) {
    setState(() {});
    _debounce?.cancel();
    final q = _search.text.trim();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final next = _c.searchProfessors(campus, q);
      setState(() {
        _c.profs = next;
      });
    });
  }

  Future<void> _open(String id) async {
    await openRoute(
      context,
      Routes.courseReviews(id),
      () => CourseReviewsPage(courseId: id),
    );
    setState(() => _c.loads++);
  }

  /// Pick one of the courses the student took, then its review form (an
  /// existing review of it opens from its course page instead).
  Future<void> _writeAny() async {
    final took = _c.toReview();
    if (took.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add the courses you took to your grades first, or you have '
            'reviewed them all.',
          ),
        ),
      );
      return;
    }
    final v = await pickSheet<String>(
      context,
      title: 'Which course?',
      searchHint: 'Search your courses',
      options: [for (final id in took) (id, '$id · ${courseTitle(id)}')],
    );
    if (v == null || !mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      reviewFormRoute(
        ReviewFormPage(courseId: v.value),
        source: 'prompt_sheet',
      ),
    );
    if (saved == true) setState(() => _c.loads++);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final store = reviewStore;
    final campus = myCampus;
    final header = RevHomeView(
      state: RevHomeData(
        eyebrow:
            campus == null
                ? 'COURSE REVIEWS'
                : campusName(campus).toUpperCase(),
      ),
      actions: const RevHomeActions(),
    );
    if (store == null || campus == null) {
      return PageFrame(
        header: header,
        children: [
          if (campus == null && store != null)
            campusPrompt(context)
          else
            const Note('Sign in with your BITS account to read reviews.'),
        ],
      );
    }
    final mineCount = myReviewedCourses().length;
    final tabs = SegmentedTrack<bool>(
      tabs: [(false, 'Courses'), (true, 'Your reviews · $mineCount')],
      value: _c.yours,
      onChanged: (v) => setState(() => _c.yours = v),
    );
    if (_c.yours) {
      return Loaded<List<Review>>(
        key: ValueKey('mine${_c.loads}'),
        serverOnly: true,
        liveReload: false,
        frame:
            (body) => PageFrame(
              header: header,
              children: [tabs, const SizedBox(height: Space.sm), body],
            ),
        cacheKey: 'reviews-mine|${myReviewedCourses().join(',')}',
        load:
            () async => [
              for (final id in myReviewedCourses())
                if (await store.mine(id) case final r?) r,
            ],
        peek: () {
          final out = <Review>[];
          for (final id in myReviewedCourses()) {
            final r = store.peekMine(id);
            if (r == null) return null;
            out.add(r);
          }
          return out;
        },
        builder: (context, mine, _) {
          final sorted = _c.shownMine(
            mine,
            _mine.text.trim(),
            electives: electiveIds(
              allCourses(),
              AppSettings.instance.discipline,
            ),
          );
          return PageFrame(
            header: header,
            children: [
              tabs,
              const SizedBox(height: Space.sm),
              SearchBox(
                controller: _mine,
                hint: 'Search your reviews',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final f in MineFilter.values)
                    PillButton(
                      label: f.label,
                      height: 30,
                      selected: _c.filter == f,
                      onPressed: () => setState(() => _c.filter = f),
                    ),
                ],
              ),
              const SizedBox(height: Space.sm),
              SortPills(
                value: _c.order,
                onChanged: (o) => setState(() => _c.order = o),
              ),
              const SizedBox(height: Space.sm),
              for (final r in sorted) ...[
                ReviewTile(
                  r: r,
                  showCourse: true,
                  onTap: () async {
                    final saved = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder:
                            (_) => ReviewFormPage(
                              courseId: r.courseId,
                              existing: r,
                            ),
                      ),
                    );
                    if (saved == true) setState(() => _c.loads++);
                  },
                  footer:
                      r.hidden
                          ? Text(
                            'Hidden by a moderator: ${r.reason ?? ''}',
                            style: TypeScale.caption.copyWith(color: p.behind),
                          )
                          : null,
                ),
                const SizedBox(height: Space.xs),
              ],
              if (sorted.isEmpty)
                Note(
                  mine.isEmpty
                      ? 'You have not reviewed anything yet. Open a course '
                          'you took to add one.'
                      : 'No reviews here',
                ),
            ],
          );
        },
      );
    }

    // The gate loads first, so no stats read fires or unlocked list flashes
    // before a locked screen replaces it.
    return GateReady(
      campus: campus,
      header: header,
      above: [tabs, const SizedBox(height: Space.sm)],
      builder: (_) => _courses(campus, store, header, tabs, p),
    );
  }

  Widget _courses(
    String campus,
    ReviewStore store,
    Widget header,
    Widget tabs,
    AppPalette p,
  ) {
    // Board ReviewsLocked: no search, no course rows, only the way out.
    if (myGate(campus) == GateState.locked) {
      return PageFrame(
        header: header,
        children: [
          tabs,
          const SizedBox(height: Space.sm),
          LockedReviews(onBack: () => setState(() => _c.loads++)),
        ],
      );
    }
    final q = _search.text.trim();
    final found = _c.searchCourses(q);
    _searchT.typed(q.length >= 2 ? q : '', found.length);
    final now = takingNow().toList()..sort();
    return Loaded<
      ({
        List<ReviewStats> now,
        List<({String courseId, ReviewStats stats})> top,
      })
    >(
      key: ValueKey('courses${_c.loads}'),
      serverOnly: true,
      liveReload: false,
      frame:
          (body) => PageFrame(
            header: header,
            children: [tabs, const SizedBox(height: Space.sm), body],
          ),
      // A reopen shows the last numbers at once and refreshes behind them.
      cacheKey: 'reviews-courses|$campus|${now.join(',')}',
      load:
          () async => (
            now: [for (final id in now) await store.stats(id, campus)],
            top: await store.mostReviewed(campus),
          ),
      peek: () {
        final stats = <ReviewStats>[];
        for (final id in now) {
          final s = store.peekStats(id, campus);
          if (s == null) return null;
          stats.add(s);
        }
        final top = store.peekMostReviewed(campus);
        return top == null ? null : (now: stats, top: top);
      },
      builder:
          (context, data, _) => PageFrame(
            header: header,
            bottom: BottomAction(
              child: PrimaryButton(
                label: 'Write a review',
                icon: Icons.rate_review_outlined,
                tall: true,
                onPressed: _writeAny,
              ),
            ),
            children: [
              tabs,
              const SizedBox(height: Space.sm),
              SearchBox(
                controller: _search,
                hint: 'Course or professor',
                onChanged: (_) => _searchChanged(campus),
              ),
              const SizedBox(height: Space.sm),
              if (q.length >= 2 && _c.profs != null)
                FutureBuilder<List<Professor>>(
                  future: _c.profs,
                  builder: (context, s) {
                    final profs = s.data ?? const <Professor>[];
                    if (profs.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionLabel('Professors'),
                        RowGroup(
                          children: [
                            for (final pr in profs)
                              NavRow(
                                icon: Icons.person_outline,
                                title: pr.name,
                                subtitle:
                                    departments[pr.department]?.name ??
                                    pr.department,
                                onTap: () {
                                  _searchT.tapped();
                                  openRoute(
                                    context,
                                    Routes.professorReviews(pr.id),
                                    () => ProfessorReviewsPage(
                                      professorId: pr.id,
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: Space.sm),
                      ],
                    );
                  },
                ),
              if (found.isNotEmpty) ...[
                const SectionLabel('Courses'),
                RowGroup(
                  children: [
                    for (final m in found)
                      NavRow(
                        icon: Icons.menu_book_outlined,
                        title: '${m.id} · ${m.title}',
                        onTap: () {
                          _searchT.tapped();
                          _c.learner.picked(m.id);
                          _open(m.id);
                        },
                      ),
                  ],
                ),
              ] else if (q.length >= 2) ...[
                const SectionLabel('Courses'),
                AppCard(
                  child: Text(
                    'No course code or name matches “${_search.text.trim()}”.',
                    style: TypeScale.body.copyWith(fontSize: 12.5),
                  ),
                ),
              ] else ...[
                if (now.isNotEmpty) ...[
                  const SectionLabel('Your courses this semester'),
                  _Rows([
                    for (final (i, id) in now.indexed)
                      (id, data.now[i], () => _open(id)),
                  ]),
                ],
                if (data.top.isNotEmpty) ...[
                  SectionLabel('Most reviewed at ${campusName(campus)}'),
                  _Rows([
                    for (final t in data.top)
                      (t.courseId, t.stats, () => _open(t.courseId)),
                  ]),
                ],
              ],
              const SizedBox(height: Space.sm),
              Text(
                q.length >= 2
                    ? 'One box for both. Any word of a name finds a professor, '
                        'and their old names too after a merge.'
                    : 'Reviews are written per professor and per semester, so '
                        'a course taught by someone new starts a fresh set '
                        'rather than inheriting an old reputation.',
                style: TypeScale.caption.copyWith(
                  height: 1.45,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
    );
  }
}

/// Board rows (§8.4): one-line title, small stars and the take-it line, a
/// chevron; no leading icon.
class _Rows extends StatelessWidget {
  const _Rows(this.rows);
  final List<(String, ReviewStats, VoidCallback)> rows;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 15),
      child: Column(
        children: [
          for (final (i, (id, st, onTap)) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: p.divider),
            InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$id · ${courseTitle(id)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TypeScale.body.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              if (st.count > 0) ...[
                                Stars(
                                  value: (st.average ?? 0).round(),
                                  size: 11,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(
                                  reviewLine(st),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TypeScale.caption.copyWith(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: p.icon),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

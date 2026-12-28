import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/grading/official_scheme.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/overrides.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/core/usage/user_habits.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/marks/add_evaluative_page.dart';
import 'package:cgpa_calculator/features/marks/marks_controller.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/features/marks/course_setup_page.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/features/marks/scheme_editor_page.dart';
import 'package:cgpa_calculator/features/marks/widgets/average_sources.dart';
import 'package:cgpa_calculator/features/marks/widgets/divergence.dart';
import 'package:cgpa_calculator/features/marks/widgets/taken_by.dart';
import 'package:cgpa_calculator/features/marks/widgets/evaluative_card.dart';
import 'package:cgpa_calculator/core/catalog/add_course.dart' show semLabel;
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/circle_icon_button.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/retired_tag.dart';
import 'package:cgpa_calculator/features/marks/views/marks_course_view.g.dart';
import 'package:cgpa_calculator/features/marks/views/marks_course_view_model.g.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// One course's marks: the running total, each evaluative, and the class
/// comparison when the user has entered one.
class MarksPage extends StatefulWidget {
  const MarksPage({
    super.key,
    required this.course,
    this.onEditCourse,
    this.remove = removeCourse,
  });

  final Course course;

  /// Opens the old course card (grades, credits). Null hides it.
  final VoidCallback? onEditCourse;

  /// Removes the course from storage (a seam for widget tests: Hive writes
  /// stall under fake time).
  final Future<void> Function(Course) remove;

  @override
  State<MarksPage> createState() => _MarksPageState();
}

class _MarksPageState extends State<MarksPage> {
  late final _m = MarksController(widget.course);
  String get _id => _m.id;

  @override
  void initState() {
    super.initState();
    _m.addListener(_changed);
    _m.init();
    TelemetryFunnels.courseOpened(
      kind: courseKind(widget.course.id, widget.course.title),
    );
    userHabits.recordCourseOpen(widget.course.id);
  }

  @override
  void dispose() {
    _m.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<bool> _ask(String name, String change) =>
      confirmDivergence(context, name: name, change: change);

  /// Asks, removes the course, and goes Home. No spinner: the removal is a
  /// local write; a failure leaves the page and says so.
  Future<void> _delete() async {
    final c = widget.course;
    final ok = await confirmDialog(
      context,
      title: 'Remove this course?',
      body: '${c.id} leaves ${semLabel(c.sem)}, with its grades.',
      cancel: 'Keep',
      action: 'Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.remove(c);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(problem(e))));
      return;
    }
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(Routes.home);
    } else {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final evals = evaluativesFor(_id);
    final s = summaryFor(_id);
    final c = widget.course;
    final grade = c.grade1 > 0 ? gradecalc(c.grade1) : null;
    final off = offeringFor(c);
    final detached = detachedFor(_id);
    final div = _m.divergence(off, evals, detached);
    final yours = div.yours;
    final changed = div.changed;
    String? tag(Evaluative e) => _m.tag(off, detached, e);

    Widget courseSetup() => CourseSetupPage(
      course: c,
      onCourseAverage: (v) => _m.setCourseAverage(off, v, _ask),
      onOutOf:
          (v) async =>
              off?.outOf == null ||
              v == off!.outOf ||
              await _m.mayChange(
                off,
                outOfGranule,
                'the scale',
                'Shown out of ${marks2(off.outOf!)} → ${marks2(v)}',
                _ask,
              ),
    );
    void editEval(String key, Evaluative e) => _open(
      AddEvaluativePage(
        courseId: _id,
        weighted: s.config.weighted,
        unassigned: s.courseTotal - s.assignedWeight + e.weight,
        existing: e,
        existingKey: key,
        averagesFrom: off,
        official: _m.officialFor(off, detached, e),
      ),
    );

    return PageFrame(
      header: KeyedSubtree(
        key: tourKey('page.course'),
        // The header is generated (`marks_course`).
        child: MarksCourseView(
          state: MarksCourseData(
            eyebrow:
                '${c.id} · ${formatCredits(c.credits)} CREDITS'.toUpperCase(),
            title: displayTitle(c.id, c.title),
            actions: KeyedSubtree(
              key: tourKey('marks.actions'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleIconButton(
                    icon: Icons.edit_outlined,
                    tooltip: 'Edit scheme',
                    onPressed:
                        () => _open(
                          SchemeEditorPage(
                            course: c,
                            onEditCourse:
                                widget.onEditCourse == null
                                    ? null
                                    : () {
                                      Navigator.of(context).pop();
                                      widget.onEditCourse!();
                                    },
                          ),
                        ),
                    size: 42,
                  ),
                  const SizedBox(width: Space.sm),
                  CircleIconButton(
                    icon: Icons.delete_outline,
                    tooltip: 'Delete course',
                    onPressed: _delete,
                    size: 42,
                  ),
                ],
              ),
            ),
          ),
          actions: const MarksCourseActions(),
        ),
      ),
      children: [
        if (isRetired(c.id))
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Row(
              children: [
                const RetiredTag(),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'No longer offered. It still counts toward your CGPA and '
                    'your degree.',
                    style: TypeScale.caption.copyWith(color: p.textMuted),
                  ),
                ),
              ],
            ),
          ),
        if (off != null && yours.isNotEmpty) ...[
          KeyedSubtree(
            key: tourKey('marks.diverged'),
            child: DivergedCard(
              yours: yours.keys.toList(),
              changed: changed,
              age: ago(DateTime.fromMillisecondsSinceEpoch(off.updatedAt)),
              body: _m.changedBody(off, evals, changed),
              onReview: () => _open(SchemeEditorPage(course: c)),
              onKeepMine: () => _m.keepMineAll(off),
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        if (termFor(c) case final term?
            when off != null ||
                c.grade1 == GradeCode.ongoing ||
                c.grade1 == GradeCode.clr)
          KeyedSubtree(
            key: tourKey('marks.takenby'),
            child: TakenByRow(
              term: term,
              professorIds: off?.professors ?? const [],
              onReviews:
                  roleStore == null
                      ? null
                      : () => openRoute(context, Routes.courseReviews(c.id)),
            ),
          ),
        KeyedSubtree(
          key: tourKey('marks.total'),
          child: _Total(
            s: s,
            grade: grade,
            onSetup: () => _open(courseSetup()),
          ),
        ),
        const SizedBox(height: Space.sm),
        KeyedSubtree(
          key: tourKey('marks.avg'),
          child: _ClassAverage(
            text: classAvgText(off?.courseAverage),
            onTap:
                () => _open(
                  AverageSourcesPage(
                    course: c,
                    courseAverage: s.config.classAverage,
                    evals: [for (final (_, e) in evals) e],
                    official: off,
                    detached: detached,
                    factor: s.factor,
                    onOpenCourse: () => _open(courseSetup()),
                    onOpenEval: (e) {
                      for (final (key, x) in evals) {
                        if (identical(x, e)) editEval(key, x);
                      }
                    },
                  ),
                ),
          ),
        ),
        const SizedBox(height: Space.md),
        if (evals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.lg),
            child: Text(
              'Add each component as it is announced — a quiz series, the '
              'mid-sem, labs. Marks can stay blank until they are out.',
              style: TypeScale.body.copyWith(
                fontWeight: FontWeight.w500,
                color: p.textMuted,
              ),
            ),
          ),
        for (final (n, (key, e)) in evals.indexed) ...[
          KeyedSubtree(
            key: n == 0 ? tourKey('marks.eval') : null,
            child: EvaluativeCard(
              e: e,
              weighted: s.config.weighted,
              onDuplicate: () => _m.duplicate(e),
              tag: tag(e),
              classAverage: off?.component(e.sourceId ?? '')?.average,
              onTap: () => editEval(key, e),
            ),
          ),
          const SizedBox(height: 7),
        ],
        if (off != null)
          for (final y in yours.entries)
            UseOfficialButton(
              name: y.key,
              onPressed: () => _m.useOfficial(off, y.value),
            ),
        for (final (_, e) in evals)
          if (tag(e) == 'NOT OFFICIAL' && e.parts.any((x) => x.marks != null))
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Text(
                '${e.name} holds your marks, so it stays until you clear it.',
                textAlign: TextAlign.center,
                style: TypeScale.caption.copyWith(
                  fontSize: 11,
                  color: p.textMuted,
                ),
              ),
            ),
        if (off != null && off.hasScheme)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs, bottom: Space.sm),
            child: KeyedSubtree(
              key: tourKey('marks.official'),
              child: Notice(
                text: const TextSpan(
                  text: 'Changing a component’s ',
                  children: [
                    TextSpan(
                      text: 'weight, out of, average or date',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text:
                          ' makes it yours: it stops updating and you keep it '
                          'current. Components you leave alone keep updating. '
                          'Your own marks never detach anything.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: Space.sm),
        KeyedSubtree(
          key: tourKey('marks.add'),
          child: PrimaryButton(
            label: 'Add evaluative',
            icon: Icons.add_rounded,
            onPressed:
                () => _open(
                  AddEvaluativePage(
                    courseId: _id,
                    weighted: s.config.weighted,
                    unassigned: s.courseTotal - s.assignedWeight,
                  ),
                ),
          ),
        ),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.s, required this.grade, required this.onSetup});

  final MarksSummary s;
  final String? grade;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final muted = TypeScale.caption.copyWith(
      fontSize: 10.5,
      color: p.onHeroMuted,
    );
    final pct = (s.gradedShare * 100).round();
    final empty = s.assignedWeight == 0;
    final delta = s.classDelta;
    final avg = s.config.classAverage;
    final mode =
        '${s.config.weighted ? 'Weighted' : 'Total marks'} · out of '
        '${marks2(s.config.displayOutOf)}';

    return Container(
      padding: const EdgeInsets.fromLTRB(17, 15, 15, 15),
      decoration: BoxDecoration(
        color: p.hero,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  label:
                      empty
                          ? 'No marks yet'
                          : 'Secured so far ${marks2(s.shownSecured)} of '
                              '${marks2(s.shownGraded)}. $pct% of the course '
                              'graded.',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SECURED SO FAR',
                        style: TypeScale.label.copyWith(
                          fontSize: 10.5,
                          color: p.onHeroMuted,
                        ),
                      ),
                      if (empty)
                        Text(
                          'No marks yet',
                          style: TypeScale.display.copyWith(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: p.onHero,
                          ),
                        )
                      else ...[
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                s.shownSecured.toStringAsFixed(2),
                                style: TypeScale.display.copyWith(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  color: p.onHero,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '/ ${marks2(s.shownGraded)}',
                                style: TypeScale.section.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: p.onHeroMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '$pct% of the course graded · ${100 - pct}% pending',
                          style: muted,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (grade != null)
                Container(
                  constraints: const BoxConstraints(minWidth: 42),
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.onHero,
                    borderRadius: BorderRadius.circular(Radii.chip),
                  ),
                  child: Text(
                    grade!,
                    style: TypeScale.gradeChip.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: p.hero,
                    ),
                  ),
                ),
            ],
          ),
          if (delta != null && avg != null) ...[
            const SizedBox(height: 9),
            Divider(height: 1, color: p.onHero.withValues(alpha: 0.13)),
            const SizedBox(height: 9),
            Semantics(
              label: deltaWords(delta, 'of the class'),
              excludeSemantics: true,
              child: Row(
                children: [
                  Icon(deltaIcon(delta), size: 18, color: p.onHero),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Text(
                      deltaWords(delta, 'of the class'),
                      style: TypeScale.body.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.onHero,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            _VersusBar(
              you: s.secured,
              classAverage: avg,
              outOf: s.gradedWeight,
            ),
            const SizedBox(height: 5),
            Text(
              'You ${s.secured.toStringAsFixed(2)} · class average '
              '${avg.toStringAsFixed(2)}',
              style: muted.copyWith(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: Space.sm),
          Semantics(
            button: true,
            label: 'Course setup: $mode',
            excludeSemantics: true,
            child: Material(
              color: p.onHero.withValues(alpha: 0.09),
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onSetup,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tune_rounded, size: 13, color: p.onHero),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          mode,
                          style: TypeScale.caption.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: p.onHero,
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
      ),
    );
  }
}

/// Board `Marks`: your share of what is graded as a bar, with a tick where
/// the class average falls.
class _VersusBar extends StatelessWidget {
  const _VersusBar({
    required this.you,
    required this.classAverage,
    required this.outOf,
  });

  final double you;
  final double classAverage;
  final double outOf;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final v = MarksController.versus(you, classAverage, outOf);
    if (v == null) return const SizedBox.shrink();
    final (a, b) = v;
    return ExcludeSemantics(
      child: SizedBox(
        height: 11,
        child: LayoutBuilder(
          builder:
              (_, c) => Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 3,
                    height: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.onHero.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 3,
                    height: 5,
                    width: c.maxWidth * a,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.onHero,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (c.maxWidth * b - 1).clamp(0.0, c.maxWidth - 2),
                    top: 0,
                    width: 2,
                    height: 11,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.onHero.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ],
              ),
        ),
      ),
    );
  }
}

/// The published course average, unlabelled; opens where every average
/// comes from (§8).
class _ClassAverage extends StatelessWidget {
  const _ClassAverage({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TypeScale.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                ),
              ),
            ),
            Text(
              'Averages',
              style: TypeScale.caption.copyWith(
                fontWeight: FontWeight.w700,
                color: p.accent,
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: p.accent),
          ],
        ),
      ),
    );
  }
}

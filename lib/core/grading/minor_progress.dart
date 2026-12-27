import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/grading/requirements.dart';
import 'package:cgpa_calculator/core/models/course_graph.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/models/minors.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/course.dart';

/// Where a minor's course stands, on the Actual profile.
enum MinorState {
  /// Passed: a letter grade or GD.
  done,

  /// In the course list, not graded yet.
  planned,

  /// Not in the list, or not passed.
  missing,
}

/// One place in a minor and the course, if any, that fills it.
class MinorSlotStatus {
  const MinorSlotStatus(
    this.slot,
    this.course,
    this.state, {
    this.overlap = false,
  });

  /// The slot, as alternatives of which one counts.
  final MinorSlot slot;

  /// The course filling the slot, if any.
  final Course? course;

  /// How far the slot is filled.
  final MinorState state;

  /// Also mandatory for the student's own degree.
  final bool overlap;

  /// The id shown: the course taken, else the slot's first.
  String get id => course?.id ?? slot.first;

  /// The title of the course taken, else of the slot's first course.
  String get title =>
      course?.title ??
      catalog.master
          .where((m) => sameCourseId(m.id, slot.first))
          .firstOrNull
          ?.title ??
      '';

  /// The credits of the course taken, else of the slot's first course, else
  /// 3.
  double get units =>
      course?.credits ??
      catalog.master
          .where((m) => sameCourseId(m.id, slot.first))
          .firstOrNull
          ?.credits ??
      3;
}

/// A student's progress towards one [Minor].
class MinorProgress {
  const MinorProgress({
    required this.minor,
    required this.core,
    required this.pools,
    required this.courses,
    required this.units,
    required this.overlapDropped,
    required this.projectsDropped,
    required this.gpa,
  });

  /// The minor being tracked.
  final Minor minor;

  /// The status of each core slot.
  final List<MinorSlotStatus> core;

  /// Per pool, in [Minor.pools] order.
  final List<List<MinorSlotStatus>> pools;

  /// Passed courses and units that count, after the overlap and project caps.
  final int courses;

  /// The units of the counted courses.
  final double units;

  /// Passed courses left out: past the overlap cap, or a second project.
  final int overlapDropped;

  /// Projects left out because only one may count.
  final int projectsDropped;

  /// GPA over the counted courses with a letter grade; null before any.
  final double? gpa;

  /// The number of core slots passed.
  int get coreDone => core.where((s) => s.state == MinorState.done).length;

  /// The number of slots passed in pool index [pool].
  int doneIn(int pool) =>
      pools[pool].where((s) => s.state == MinorState.done).length;

  /// The number of elective slots passed across all pools.
  int get electivesDone => [
    for (var i = 0; i < pools.length; i++) doneIn(i),
  ].fold(0, (a, b) => a + b);

  /// Whether every requirement of the minor is met.
  bool get complete =>
      coreDone == core.length &&
      electivesDone >= minor.electives &&
      [
        for (var i = 0; i < pools.length; i++) doneIn(i) >= minor.pools[i].min,
      ].every((ok) => ok) &&
      courses >= minor.courses &&
      units >= minor.units &&
      (gpa ?? 0) >= minorMinGpa;
}

/// How far [all] goes towards [minor] under [discipline].
MinorProgress minorProgress(
  Minor minor,
  Iterable<Course> all,
  String discipline,
) {
  // A repeated course is its deciding attempt, as in the CGPA.
  final attempts = latestAttempts(
    all,
    Profile.actual,
    semestersFor(discipline),
  );
  final used = <Course>{};
  bool passed(Course c) => c.grade1 > 0 || creditsWithoutPoints(c.grade1);
  bool core(Course c) => switch (auditCategory(c, discipline)) {
    null || Elective.cdc1 || Elective.cdc2 => true,
    _ => false,
  };

  MinorSlotStatus fill(MinorSlot slot) {
    final found = [
      for (final c in attempts)
        if (!used.contains(c) && slot.any((id) => courseGraph.same(c.id, id)))
          c,
    ];
    final best =
        found.where(passed).firstOrNull ??
        found
            .where(
              (c) => c.grade1 == GradeCode.clr || c.grade1 == GradeCode.ongoing,
            )
            .firstOrNull;
    if (best == null) return MinorSlotStatus(slot, null, MinorState.missing);
    used.add(best);
    return MinorSlotStatus(
      slot,
      best,
      passed(best) ? MinorState.done : MinorState.planned,
      overlap: core(best),
    );
  }

  final coreSlots = minor.core.map(fill).toList();
  final poolSlots = [for (final p in minor.pools) p.courses.map(fill).toList()];

  // Core first, then electives: the core has to count.
  final counted = <Course>[], overlapping = <Course>[];
  var overlapDropped = 0, projects = 0, projectsDropped = 0;
  for (final s in [...coreSlots, ...poolSlots.expand((p) => p)]) {
    final c = s.course;
    if (c == null || s.state != MinorState.done) continue;
    if (minor.projects.contains(c.id)) {
      if (projects == 1) {
        projectsDropped++;
        continue;
      }
      projects++;
    }
    if (s.overlap) {
      if (overlapping.length == minorOverlapCourses ||
          tally([...overlapping, c], Profile.actual).shownCredits >
              minorOverlapUnits) {
        overlapDropped++;
        continue;
      }
      overlapping.add(c);
    }
    counted.add(c);
  }
  final total = tally(counted, Profile.actual);
  return MinorProgress(
    minor: minor,
    core: coreSlots,
    pools: poolSlots,
    courses: counted.length,
    units: total.shownCredits,
    overlapDropped: overlapDropped,
    projectsDropped: projectsDropped,
    gpa: total.gradedCredits == 0 ? null : total.gpa,
  );
}

import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/storage/course_order.dart';
import 'package:cgpa_calculator/course.dart';

/// What the nav's four tabs show. Matches `selectedprofile` 1–4.
enum SemesterMode {
  actual,
  expected,
  compare,
  offshoot;

  /// The mode for `selectedprofile` [id], clamped to 1–4.
  static SemesterMode fromProfileId(int id) => values[(id - 1).clamp(0, 3)];

  /// The grade column this tab edits, or `null` for Compare and Offshoot.
  Profile? get profile => switch (this) {
    actual => Profile.actual,
    expected => Profile.expected,
    _ => null,
  };
}

/// Sort options. [key] is the string stored in `currentsort`.
enum CourseSort {
  creditsAsc('Sort by Credits(Asc)', 'Credits ↑'),
  creditsDesc('Sort by Credits(Des)', 'Credits ↓'),
  gradesAsc('Sort by Grades(Asc)', 'Grade ↑'),
  gradesDesc('Sort by Grades(Des)', 'Grade ↓'),

  /// The order the student dragged the rows into. Once a row is dragged the
  /// other sorts stop applying until one is picked again.
  custom(customSortKey, 'Custom');

  const CourseSort(this.key, this.label);

  /// The value stored in `currentsort`.
  final String key;

  /// The short name shown in the sort menu.
  final String label;

  /// The sort stored as [key], or [creditsAsc] for an unknown key.
  static CourseSort fromKey(String key) =>
      values.firstWhere((s) => s.key == key, orElse: () => creditsAsc);
}

/// GPA figures for one profile.
class ProfileFigures {
  const ProfileFigures({
    required this.term,
    required this.overall,
    this.previous,
  });
  final GpaTally term;

  /// The CGPA after this semester (later semesters left out).
  final GpaTally overall;

  /// The CGPA at the end of the last graded semester before this one; null
  /// when there is none.
  final GpaTally? previous;
}

/// Everything the semester screen displays, computed once per build from the
/// store. Holds no state and never touches Hive.
class SemesterData {
  SemesterData({
    required this.sem,
    required this.semesters,
    required this.courses,
    required this.mode,
    required this.sort,
    required this.actual,
    required this.expected,
    required this.profileNames,
    required this.compared,
    required this.comparedFigures,
    this.replaced = const {},
  });

  factory SemesterData.from({
    required Iterable<Course> allCourses,
    required List<Course> visible,
    required String sem,
    required List<String> semesters,
    required String discipline,
    required SemesterMode mode,
    required CourseSort sort,
    required List<String> profileNames,
    (int, int) compared = (1, 2),
  }) {
    // Every semester ordered before this one, for "last semester's" CGPA:
    // the same progression the Stats page draws.
    final before = semesters.takeWhile((s) => s != sem).toList();
    // The CGPA as it stood after [sem]: an earlier semester's tab leaves out
    // the semesters after it.
    final after = semesters.skipWhile((s) => s != sem).skip(1).toSet();
    ProfileFigures figures(Profile p) => ProfileFigures(
      term: semesterTally(
        allCourses,
        sem: sem,
        discipline: discipline,
        profile: p,
      ),
      overall: cumulativeTally(
        allCourses,
        discipline: discipline,
        profile: p,
        leaveOut: after,
      ),
      previous:
          progression(
            allCourses,
            semesters: before.length == semesters.length ? const [] : before,
            discipline: discipline,
            profile: p,
          ).lastOrNull?.running,
    );
    return SemesterData(
      sem: sem,
      semesters: semesters,
      courses: visible,
      mode: mode,
      sort: sort,
      actual: figures(Profile.actual),
      expected: figures(Profile.expected),
      profileNames: profileNames,
      compared: compared,
      comparedFigures: (
        figures(Profile.fromId(compared.$1)!),
        figures(Profile.fromId(compared.$2)!),
      ),
      replaced: {
        for (final id in {1, 2, compared.$1, compared.$2})
          id: replacedAttempts(
            allCourses,
            discipline: discipline,
            profile: Profile.fromId(id)!,
          ),
      },
    );
  }

  final String sem;
  final List<String> semesters;

  /// This semester's courses, already filtered and sorted.
  final List<Course> courses;
  final SemesterMode mode;
  final CourseSort sort;
  final ProfileFigures actual;
  final ProfileFigures expected;

  /// Every profile's name, profile 1 first.
  final List<String> profileNames;

  /// The two profile ids Compare shows, and their figures.
  final (int, int) compared;
  final (ProfileFigures, ProfileFigures) comparedFigures;

  /// By profile id, the attempts a later repeat replaced ([replacedAttempts]).
  final Map<int, Set<Course>> replaced;

  /// The profiles shown now in which [c] was replaced.
  Set<int> replacedIn(Course c) => {
    for (final id in switch (mode) {
      SemesterMode.compare => {compared.$1, compared.$2},
      SemesterMode.expected => {2},
      _ => {1},
    })
      if (replaced[id]?.contains(c) ?? false) id,
  };

  /// Figures for the tab being shown; Actual's for compare and offshoot.
  ProfileFigures get current =>
      mode == SemesterMode.expected ? expected : actual;

  /// The user's name for grade profile [profile] (1-based).
  String nameOf(int profile) => profileNames[profile - 1];

  /// The sentence under the greeting.
  String get editorial {
    if (mode == SemesterMode.compare) {
      return 'Comparing ${nameOf(compared.$1)} and ${nameOf(compared.$2)} '
          'grades';
    }
    if (mode == SemesterMode.offshoot) return 'Your offshoot, scored.';
    final f = current;
    if (f.overall.gradedCredits == 0) {
      return 'Add your courses and grades to see your CGPA.';
    }
    if (f.term.gradedCredits == 0) return 'Nothing graded in $sem yet.';
    final prev = f.previous;
    // No last semester, no comparison with one.
    if (prev == null) return 'Nothing graded before $sem to compare with.';
    final yours =
        mode == SemesterMode.expected ? 'Your expected CGPA' : 'Your CGPA';
    final diff = f.overall.rounded - prev.rounded;
    if (diff.abs() < 0.005) return '$yours is the same as last semester\'s.';
    final by = diff.abs().toStringAsFixed(2);
    return '$yours is $by ${diff > 0 ? 'above' : 'below'} last semester\'s.';
  }

  /// The bold part of [editorial], if any.
  String? get editorialEmphasis {
    final m = RegExp(
      r'\d+\.\d\d (above|below)|the same as',
    ).firstMatch(editorial);
    return m?.group(0);
  }
}

/// A GPA for display: "–" when nothing is graded.
String formatGpa(GpaTally t) => t.gradedCredits == 0 ? '–' : t.fixed;

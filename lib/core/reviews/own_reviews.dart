/// The signed-in student's review store and what this device remembers of
/// their own reviews.
library;

import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/reviews/review_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:hive_ce/hive.dart';

/// The signed-in user's review store, or `null` before sign-in.
ReviewStore? get reviewStore => switch (roleStore) {
  final r? => ReviewStore(r.db, uid: myUid, roles: r),
  null => null,
};

/// The signed-in student's campus, from their address.
String? get myCampus => viewCampus();

// ---- Your reviews (§16.3 fix 4): course ids in the user's own data --------

const _myReviewsKey = 'myReviews';

Box? get _settings =>
    Hive.isBoxOpen('settingsBox') ? Hive.box('settingsBox') : null;

/// The courses this device has reviewed, remembered locally so the UI can
/// say "Edit your review" without a Firestore read.
List<String> myReviewedCourses() => [
  for (final c in _settings?.get(_myReviewsKey) as List? ?? const []) '$c',
];

/// Adds [courseId] to [myReviewedCourses].
Future<void> rememberReview(String courseId) async {
  final s = _settings;
  if (s == null) return;
  final all = {...myReviewedCourses(), courseId};
  await s.put(_myReviewsKey, all.toList()..sort());
}

/// The course as the student took it: their row and its term, when the
/// term has begun (fix 5: taking a course is self-declared).
({Course course, String term})? tookIt(String courseId) {
  final batch = batchOfAddress(roleStore?.me ?? '');
  if (batch == null) return null;
  for (final c in allCourses()) {
    if (c.id != courseId) continue;
    final term = termOf(batch % 100, c.sem);
    if (term != null && term.compareTo(currentTerm(DateTime.now())) <= 0) {
      return (course: c, term: term);
    }
  }
  return null;
}

/// The grades a review can carry; `ND` is "not disclosed".
const reviewGrades = [
  'A',
  'A-',
  'B',
  'B-',
  'C',
  'C-',
  'D',
  'E',
  'NC',
  'RC',
  'W',
  'ND',
];

/// [g] as shown: `ND` in words.
String gradeName(String g) => g == 'ND' ? 'Not disclosed' : g;

/// Marks as typed or shown: no trailing ".0".
String marksText(num m) => m == m.roundToDouble() ? '${m.round()}' : '$m';

/// The student's own (Actual) grade for [courseId], when it is one a review
/// can carry; the form prefills it.
String? ownGrade(String courseId) {
  final g = switch (tookIt(courseId)) {
    final t? => gradecalc(t.course.grade1),
    _ => null,
  };
  return g != null && g != 'ND' && reviewGrades.contains(g) ? g : null;
}

/// The student's total marks for [courseId] once every component is graded;
/// null before that, so a part-way total is never offered as the result.
num? ownMarks(String courseId) {
  if (!Hive.isBoxOpen(marksBoxName)) return null;
  final s = summaryFor(courseId);
  if (s.gradedWeight <= 0 || s.gradedShare < 0.999) return null;
  return (s.shownSecured * 10).round() / 10;
}

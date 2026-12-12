import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/professors/professor.dart';
import 'package:cgpa_calculator/core/professors/professor_store.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/core/reviews/review.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';

/// What the course page shows above the reviews.
typedef CourseMeta =
    ({
      ReviewStats course,
      List<(Professor, ReviewStats)> taughtBy,
      String? now,
      Review? mine,
    });

/// One course's reviews page state: the professor, semester, order and
/// "more" filters, the loaded reviews, and the loads that build them from
/// the server ([meta], [load]) or the saved copies ([peek]).
class CourseReviewsController {
  CourseReviewsController(this.courseId, {String? professorId})
    : prof = professorId,
      picked = professorId != null;

  final String courseId;
  String? prof;
  bool picked;
  String? sem;

  /// Null is "All": the unsorted default, newest first.
  ReviewOrder? order;

  /// Reviews shown so far; More reviews adds 10.
  int visible = 10;
  final reviews = <Review>[];
  int loads = 0;
  final names = <String, String>{};

  String get campus => myCampus ?? '';

  /// Whether any filter is set.
  bool filtered(String? year, String text) =>
      prof != null || year != null || sem != null || text.isNotEmpty;

  /// Clears the semester, order and professor filters (the professor
  /// counts as picked, so it stays "All").
  void clearFilters() {
    sem = null;
    order = null;
    prof = null;
    picked = true;
  }

  /// [meta], then the reviews.
  Future<CourseMeta> load() async {
    final m = await meta();
    reviews
      ..clear()
      ..addAll(await reviewStore!.all(courseId, campus));
    return m;
  }

  Future<CourseMeta> meta() async {
    final store = reviewStore!;
    final profs = ProfessorStore(roleStore!.db);
    final by = await store.byProfessor(courseId, campus);
    // Merged duplicates count as their survivor (§16.3 fix 7).
    final groups = <String, (Professor, ReviewStats)>{};
    for (final e in by.entries) {
      final p = await profs.get(e.key);
      if (p == null) continue;
      names[e.key] = p.name;
      final g = groups[p.id];
      groups[p.id] = (p, g == null ? e.value : g.$2 + e.value);
    }
    final off = await offeringSource?.get(
      courseId,
      campus,
      currentTerm(DateTime.now()),
    );
    String? now;
    for (final id in off?.professors ?? const <String>[]) {
      final p = await profs.get(id);
      if (p != null) {
        now = p.id;
        names[id] = p.name;
        groups.putIfAbsent(p.id, () => (p, const ReviewStats()));
        break;
      }
    }
    // Opened from a professor who has no reviews here yet.
    if (prof case final id? when !groups.containsKey(id)) {
      final p = await profs.get(id);
      if (p != null) {
        names[id] = p.name;
        prof = p.id;
        groups.putIfAbsent(p.id, () => (p, const ReviewStats()));
      }
    }
    if (!picked) prof = now;
    return (
      course: await store.stats(courseId, campus),
      taughtBy: groups.values.toList()..sort((a, b) => b.$2.count - a.$2.count),
      now: now,
      mine: await store.mine(courseId),
    );
  }

  /// [meta] and the reviews from the saved copies; null if any part is
  /// not saved.
  CourseMeta? peek() {
    final store = reviewStore!;
    final profs = ProfessorStore(roleStore!.db);
    final by = store.peekByProfessor(courseId, campus);
    final course = store.peekStats(courseId, campus);
    if (by == null || course == null) return null;
    final names = <String, String>{};
    final groups = <String, (Professor, ReviewStats)>{};
    for (final e in by.entries) {
      final p = profs.peekResolved(e.key);
      // A professor known to be gone is skipped, as [meta] does; only one
      // never looked up means the copy is incomplete.
      if (p == null) {
        if (profs.peekSaved(e.key)) continue;
        return null;
      }
      names[e.key] = p.name;
      final g = groups[p.id];
      groups[p.id] = (p, g == null ? e.value : g.$2 + e.value);
    }
    final off = cachedOffering(courseId, campus, currentTerm(DateTime.now()));
    String? now;
    for (final id in off?.professors ?? const <String>[]) {
      final p = profs.peekResolved(id);
      if (p != null) {
        now = p.id;
        names[id] = p.name;
        groups.putIfAbsent(p.id, () => (p, const ReviewStats()));
        break;
      }
    }
    var pr = prof;
    if (pr != null && !groups.containsKey(pr)) {
      final p = profs.peekResolved(pr);
      if (p != null) {
        names[pr] = p.name;
        pr = p.id;
        groups.putIfAbsent(p.id, () => (p, const ReviewStats()));
      } else if (!profs.peekSaved(pr)) {
        return null;
      }
    }
    if (!picked) pr = now;
    final all = store.peekAll(courseId, campus);
    if (all == null) return null;
    this.names.addAll(names);
    prof = pr;
    reviews
      ..clear()
      ..addAll(all);
    return (
      course: course,
      taughtBy: groups.values.toList()..sort((a, b) => b.$2.count - a.$2.count),
      now: now,
      mine: store.peekMine(courseId),
    );
  }
}

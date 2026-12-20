import 'package:cgpa_calculator/mastercourselist.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/catalog/course_labels.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/professors/professor.dart';
import 'package:cgpa_calculator/core/professors/professor_store.dart';
import 'package:cgpa_calculator/core/reviews/mine_filter.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/core/reviews/review.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/search/hints.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';

/// "87% take it · 12 reviews", or "No reviews yet".
String reviewLine(ReviewStats s) =>
    s.count == 0
        ? 'No reviews yet'
        : '${s.recommendPercent}% take it · ${s.count} review'
            '${s.count == 1 ? '' : 's'}';

/// The reviews home's state and decisions: which tab, the filter and order
/// of "your reviews", what can be reviewed, and the searches.
class ReviewsHomeController {
  ReviewsHomeController({this.yours = false});

  bool yours;
  ReviewOrder order = ReviewOrder.recent;
  MineFilter filter = MineFilter.all;

  /// Bumped to rebuild the loaded lists.
  int loads = 0;
  Future<List<Professor>>? profs;
  final learner = QueryLearner();

  void dispose() => learner.dispose();

  /// Professors matching [q] on [campus]; null under two letters.
  Future<List<Professor>>? searchProfessors(String campus, String q) =>
      q.length < 2 ? null : ProfessorStore(roleStore!.db).search(campus, q);

  /// The courses the student took and has not reviewed, sorted.
  List<String> toReview() {
    final done = myReviewedCourses().toSet();
    return {
        for (final c in allCourses())
          if (!done.contains(c.id) && tookIt(c.id) != null) c.id,
      }.toList()
      ..sort();
  }

  /// Catalogue courses matching [q] (two letters or more), at most 20.
  List<Mastercourselist> searchCourses(String q) =>
      q.length < 2
          ? const []
          : learner
              .widen(
                q,
                (ph) => catalog.master.where(
                  (m) => textMatches(ph, '${m.id} ${m.title}'),
                ),
                (m) => m.id,
              )
              .take(20)
              .toList();

  /// [mine] filtered by [filter] and the search text [mq], in [order];
  /// [electives] are the student's elective course ids.
  List<Review> shownMine(
    List<Review> mine,
    String mq, {
    required Set<String> electives,
  }) {
    final phrases = queryPhrases(mq);
    final shown = filterMine(
      mine,
      filter,
      taking: takingNow(),
      electives: electives,
    );
    return [
      for (final r in shown)
        if (mq.isEmpty ||
            phrases.any(
              (ph) => textMatches(
                ph,
                '${r.courseId} ${courseTitle(r.courseId)} ${r.text ?? ''}',
              ),
            ))
          r,
    ]..sort(
      (a, b) => switch (order) {
        ReviewOrder.recent => b.createdAt - a.createdAt,
        ReviewOrder.helpful => b.helpful - a.helpful,
        ReviewOrder.highest => b.stars - a.stars,
        ReviewOrder.lowest => a.stars - b.stars,
      },
    );
  }
}

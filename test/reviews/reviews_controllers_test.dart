import 'package:cgpa_calculator/core/reviews/review.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews_controller.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reviewLine: none, one, many', () {
    expect(reviewLine(const ReviewStats()), 'No reviews yet');
    expect(
      reviewLine(const ReviewStats(count: 1, starSum: 4, recommendCount: 1)),
      '100% take it · 1 review',
    );
    expect(
      reviewLine(const ReviewStats(count: 3, starSum: 12, recommendCount: 2)),
      '67% take it · 3 reviews',
    );
  });

  test('home controller starts on the tab it was given', () {
    final c = ReviewsHomeController(yours: true);
    expect(c.yours, isTrue);
    expect(c.order, ReviewOrder.recent);
    expect(c.loads, 0);
    c.dispose();
  });

  test('a course opened from a professor starts with that one picked', () {
    final a = CourseReviewsController('CS F111', professorId: 'p1');
    expect((a.prof, a.picked), ('p1', true));
    final b = CourseReviewsController('CS F111');
    expect((b.prof, b.picked), (null, false));
  });

  test(
    'filtered is true when any of professor, year, semester, text is set',
    () {
      final c = CourseReviewsController('CS F111');
      expect(c.filtered(null, ''), isFalse);
      expect(c.filtered('2023-24', ''), isTrue);
      expect(c.filtered(null, 'quiz'), isTrue);
      c.sem = '1';
      expect(c.filtered(null, ''), isTrue);
    },
  );

  test('clearFilters keeps the professor on All, not back to "now"', () {
    final c =
        CourseReviewsController('CS F111', professorId: 'p1')
          ..sem = '2'
          ..order = ReviewOrder.helpful;
    c.clearFilters();
    expect((c.prof, c.picked, c.sem, c.order), (null, true, null, null));
    expect(c.filtered(null, ''), isFalse);
  });
}

import 'package:cgpa_calculator/admin/open_as.dart';
import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/features/contribute/add_page.dart';
import 'package:cgpa_calculator/features/resources/resource_course_page.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// registerModules() runs in test/flutter_test_config.dart.
void main() {
  testWidgets('every cross-feature target builds bare', (t) async {
    for (final l in [
      Routes.representatives,
      Routes.reviews,
      Routes.courseReviews('EEE F111'),
      Routes.resources,
      Routes.resourceCourse('EEE F111'),
      Routes.contribute,
      Routes.contributeApply,
      Routes.contributeAdd,
      Routes.welcome,
      Routes.previewCampus,
      Routes.roles,
    ]) {
      await t.pumpWidget(MaterialApp(home: barePage(l)));
      await t.pump();
      expect(find.byType(NotFoundPage), findsNothing, reason: l);
      expect(t.takeException(), isNull, reason: l);
    }
  });

  testWidgets('Open as is the admin page, not Working as', (t) async {
    await t.runAsync(loadAdmin);
    await t.pumpWidget(MaterialApp(home: barePage(Routes.openAs)));
    expect(find.byType(OpenAsPage), findsOneWidget);
  });

  testWidgets('the id and query reach the page', (t) async {
    await t.pumpWidget(
      MaterialApp(home: barePage('/more/resources/CS%20F111')),
    );
    expect(
      t.widget<ResourceCoursePage>(find.byType(ResourceCoursePage)).courseId,
      'CS F111',
    );
    await t.pumpWidget(
      MaterialApp(home: barePage('/more/reviews/CS%20F111?professor=p1')),
    );
    final r = t.widget<CourseReviewsPage>(find.byType(CourseReviewsPage));
    expect([r.courseId, r.professorId], ['CS F111', 'p1']);
    await t.pumpWidget(MaterialApp(home: barePage(Routes.contributeAddCourse)));
    expect(t.widget<AddPage>(find.byType(AddPage)).course, isTrue);
  });

  testWidgets('an unknown location is NotFound', (t) async {
    await t.pumpWidget(MaterialApp(home: barePage('/more/nowhere')));
    expect(find.byType(NotFoundPage), findsOneWidget);
  });
}

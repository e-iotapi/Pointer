import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/features/contribute/add_page.dart';
import 'package:cgpa_calculator/features/contribute/apply_page.dart';
import 'package:cgpa_calculator/features/contribute/contribute_page.dart';
import 'package:cgpa_calculator/features/marks/marks_page.dart';
import 'package:cgpa_calculator/features/more/representatives_page.dart';
import 'package:cgpa_calculator/features/resources/resource_course_page.dart';
import 'package:cgpa_calculator/features/resources/resources_page.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home.dart';
import 'package:cgpa_calculator/features/roles/rep_profile.dart';
import 'package:cgpa_calculator/features/roles/role_switch_page.dart';
import 'package:cgpa_calculator/features/setup/campus_pick_page.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:flutter/widgets.dart';

/// The pages a feature opens by route name ([openRoute]) that another
/// feature owns, so the caller imports none of them. Used only when no router
/// is above (widget tests); the app's own routes are in `router.dart`.
/// Temporary: W4's modules register their own routes.
void registerBarePages() {
  bareNotFound = () => const NotFoundPage();
  for (final m in modules) {
    m.bare.forEach(registerBarePage);
  }
  registerBarePage(
    Routes.representatives,
    (_, _) => const RepresentativesPage(),
  );
  registerBarePage(Routes.reviews, (_, _) => const ReviewsHome());
  registerBarePage(
    '${Routes.reviews}/:id',
    (u, _) => CourseReviewsPage(
      courseId: u.pathSegments.last,
      professorId: u.queryParameters['professor'],
    ),
  );
  registerBarePage(Routes.resources, (_, _) => const ResourcesPage());
  registerBarePage(
    '${Routes.resources}/:id',
    (u, _) => ResourceCoursePage(courseId: u.pathSegments.last),
  );
  registerBarePage(Routes.contribute, (_, _) => const ContributePage());
  registerBarePage(Routes.contributeApply, (_, _) => const ApplyPage());
  registerBarePage(
    Routes.contributeAdd,
    (u, _) => AddPage(course: u.queryParameters['course'] == '1'),
  );
  registerBarePage('/course/:id', (u, extra) {
    final id = u.pathSegments.last;
    final c = allCourses().where((c) => c.id == id).firstOrNull;
    return c == null
        ? const NotFoundPage()
        : MarksPage(course: c, onEditCourse: extra as VoidCallback?);
  });
  registerBarePage(Routes.welcome, (_, _) => const RepProfilePage());
  registerBarePage(Routes.previewCampus, (_, _) => const CampusPickPage());
  registerBarePage(Routes.roles, (_, _) => const RoleSwitchPage());
  registerBarePage(Routes.openAs, (_, _) => const RoleSwitchPage());
}

import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/marks/marks_page.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

Course? _course(GoRouterState s) {
  final id = s.pathParameters['id'];
  return allCourses().where((c) => c.id == id).firstOrNull;
}

/// The marks page of one course.
final marksModule = FeatureModule(
  id: 'marks',
  routes: [
    GoRoute(
      path: 'course/:id',
      // A link to a course this user does not hold goes Home.
      redirect: (_, s) => _course(s) == null ? Routes.home : null,
      builder:
          (_, s) => MarksPage(
            course: _course(s)!,
            onEditCourse: s.extra as VoidCallback?,
          ),
    ),
  ],
  bare: {
    '/course/:id': (u, extra) {
      final id = u.pathSegments.last;
      final c = allCourses().where((c) => c.id == id).firstOrNull;
      return c == null
          ? const NotFoundPage()
          : MarksPage(course: c, onEditCourse: extra as VoidCallback?);
    },
  },
);

import 'package:cgpa_calculator/features/reviews/compulsory_pick.dart';
import 'package:cgpa_calculator/features/reviews/reviews_home.dart';
import 'package:cgpa_calculator/features/reviews/course_reviews.dart';
import 'package:cgpa_calculator/features/reviews/professor_reviews.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Course and professor reviews, opened from the More hub.
final reviewsModule = FeatureModule(
  id: 'reviews',
  moreRoutes: [
    GoRoute(
      path: 'reviews',
      builder: (_, _) => const ReviewsHome(),
      routes: [
        // Before :courseId: no course code is "professor".
        GoRoute(
          path: 'compulsory',
          redirect: (_, _) => viewCampus() == null ? Routes.reviews : null,
          builder: (_, _) => const CompulsoryPickPage(),
        ),
        GoRoute(
          path: 'professor/:id',
          builder:
              (_, s) =>
                  ProfessorReviewsPage(professorId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: ':courseId',
          builder:
              (_, s) => CourseReviewsPage(
                courseId: s.pathParameters['courseId']!,
                professorId: s.uri.queryParameters['professor'],
              ),
        ),
      ],
    ),
  ],
  moreEntries: [
    MoreEntry(
      id: 'reviews',
      order: 10,
      tourId: 'more.reviews',
      builder:
          (context) => MoreCard(
            icon: Icons.rate_review_outlined,
            title: 'Course reviews',
            subtitle: 'Search any course, filter by the professor teaching it',
            onTap: () => openRoute(context, Routes.reviews),
          ),
    ),
  ],
  bare: {
    Routes.reviews: (_, _) => const ReviewsHome(),
    '${Routes.reviews}/:id':
        (u, _) => CourseReviewsPage(
          courseId: u.pathSegments.last,
          professorId: u.queryParameters['professor'],
        ),
  },
);

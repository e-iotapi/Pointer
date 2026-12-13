import 'package:cgpa_calculator/features/reviews/reviews_pages.dart'
    deferred as pages;
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/professors/professor_store.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/core/storage/offerings.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

final _lib = DeferredLib(() => pages.loadLibrary());

List<DataJob> _jobs(DataCtx c) {
  final reviews = reviewStore!, campus = c.campus;
  return [
    // The lock decides what Reviews draws, so its first frame must know it.
    if (gateStore case final g?)
      DataJob('reviews:gate', 2, () async {
        await g.of(campus);
        await recoverMyReviews(campus);
        return null;
      }, markerPath: Paths.reviewGate),
    DataJob(
      'reviews:most',
      2,
      () => reviews.mostReviewed(campus),
      markerPath: Paths.reviews,
    ),
    for (final x in c.taking)
      DataJob('reviews:stats:$x', 2, () => reviews.stats(x, campus)),
    for (final x in myReviewedCourses())
      DataJob('reviews:mine:$x', 2, () => reviews.mine(x)),
    for (final x in c.taking) ...[
      DataJob('reviews:page:$x', 3, () => reviews.page(x, campus)),
      DataJob('reviews:byprof:$x', 3, () => reviews.byProfessor(x, campus)),
      for (final id
          in cachedOffering(x, campus, c.term)?.professors ?? const <String>[])
        DataJob(
          'reviews:prof:$x:$id',
          3,
          () => ProfessorStore(c.roles.db).get(id),
        ),
    ],
  ];
}

/// Course and professor reviews, opened from the More hub.
final reviewsModule = FeatureModule(
  id: 'reviews',
  lib: _lib,
  dataJobs: _jobs,
  moreRoutes: [
    GoRoute(
      path: 'reviews',
      builder: (_, _) => _lib.page(() => pages.ReviewsHome()),
      routes: [
        // Before :courseId: no course code is "professor".
        GoRoute(
          path: 'compulsory',
          redirect: (_, _) => viewCampus() == null ? Routes.reviews : null,
          builder: (_, _) => _lib.page(() => pages.CompulsoryPickPage()),
        ),
        GoRoute(
          path: 'professor/:id',
          builder:
              (_, s) => _lib.page(
                () => pages.ProfessorReviewsPage(
                  professorId: s.pathParameters['id']!,
                ),
              ),
        ),
        GoRoute(
          path: ':courseId',
          builder:
              (_, s) => _lib.page(
                () => pages.CourseReviewsPage(
                  courseId: s.pathParameters['courseId']!,
                  professorId: s.uri.queryParameters['professor'],
                ),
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
    Routes.reviews: (_, _) => _lib.page(() => pages.ReviewsHome()),
    '${Routes.reviews}/:id':
        (u, _) => _lib.page(
          () => pages.CourseReviewsPage(
            courseId: u.pathSegments.last,
            professorId: u.queryParameters['professor'],
          ),
        ),
  },
);

import 'package:cgpa_calculator/features/resources/resources_page.dart';
import 'package:cgpa_calculator/features/resources/resource_courses_page.dart';
import 'package:cgpa_calculator/features/resources/bookmarks_page.dart';
import 'package:cgpa_calculator/features/resources/resource_degree_page.dart';
import 'package:cgpa_calculator/features/resources/resource_course_page.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Course and degree resources, opened from the More hub.
final resourcesModule = FeatureModule(
  id: 'resources',
  moreRoutes: [
    GoRoute(
      path: 'resources',
      builder: (_, _) => const ResourcesPage(),
      routes: [
        GoRoute(
          path: 'courses',
          builder: (_, _) => const ResourceCoursesPage(),
        ),
        GoRoute(path: 'bookmarked', builder: (_, _) => const BookmarksPage()),
        // A degree code (A7) or a course id (CS F372).
        GoRoute(
          path: ':id',
          builder: (c, s) {
            final id = s.pathParameters['id']!;
            return departmentOfProgramme(id) != null
                ? ResourceDegreePage(
                  code: id,
                  onRepresentatives: () => c.push(Routes.representatives),
                )
                : ResourceCoursePage(courseId: id);
          },
        ),
      ],
    ),
  ],
  moreEntries: [
    MoreEntry(
      id: 'resources',
      order: 20,
      tourId: 'more.resources',
      builder:
          (context) => MoreCard(
            icon: Icons.link_rounded,
            title: 'Resources',
            subtitle: 'Drive links, notes and papers, by degree',
            onTap: () => openRoute(context, Routes.resources),
          ),
    ),
  ],
  bare: {
    Routes.resources: (_, _) => const ResourcesPage(),
    '${Routes.resources}/:id':
        (u, _) => ResourceCoursePage(courseId: u.pathSegments.last),
  },
);

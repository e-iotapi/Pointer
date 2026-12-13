import 'package:cgpa_calculator/features/resources/resources_pages.dart'
    deferred as pages;
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

final _lib = DeferredLib(() => pages.loadLibrary());

/// Course and degree resources, opened from the More hub.
final resourcesModule = FeatureModule(
  id: 'resources',
  lib: _lib,
  moreRoutes: [
    GoRoute(
      path: 'resources',
      builder: (_, _) => _lib.page(() => pages.ResourcesPage()),
      routes: [
        GoRoute(
          path: 'courses',
          builder: (_, _) => _lib.page(() => pages.ResourceCoursesPage()),
        ),
        GoRoute(
          path: 'bookmarked',
          builder: (_, _) => _lib.page(() => pages.BookmarksPage()),
        ),
        // A degree code (A7) or a course id (CS F372).
        GoRoute(
          path: ':id',
          builder: (c, s) {
            final id = s.pathParameters['id']!;
            return _lib.page(
              () =>
                  departmentOfProgramme(id) != null
                      ? pages.ResourceDegreePage(
                        code: id,
                        onRepresentatives: () => c.push(Routes.representatives),
                      )
                      : pages.ResourceCoursePage(courseId: id),
            );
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
    Routes.resources: (_, _) => _lib.page(() => pages.ResourcesPage()),
    '${Routes.resources}/:id':
        (u, _) => _lib.page(
          () => pages.ResourceCoursePage(courseId: u.pathSegments.last),
        ),
  },
);

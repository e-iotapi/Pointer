import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/features/more/more_page.dart';
import 'package:cgpa_calculator/features/more/representatives_page.dart';
import 'package:cgpa_calculator/shared/widgets/timetable_view.dart';
import 'package:go_router/go_router.dart';

/// The More hub and the pages it opens (owner, 2026-10-06). [children] are
/// the other modules' `moreRoutes`, passed in so this file does not import
/// `features.dart` (a cycle).
FeatureModule moreModule(List<RouteBase> children) => FeatureModule(
  id: 'more',
  routes: [
    GoRoute(
      path: 'more',
      builder: (_, _) => const MorePage(),
      routes: [
        ...children,
        GoRoute(
          path: 'semesters',
          builder:
              (_, s) => PastSemestersPage(
                campus:
                    s.uri.queryParameters['campus'] ?? viewCampus() ?? 'goa',
                liveSem: s.uri.queryParameters['live'],
                onOpen:
                    (c, campus, sem) =>
                        c.push(Routes.pastSemester(campus, sem)),
              ),
          routes: [
            GoRoute(
              path: 'view',
              builder:
                  (_, s) => TimetableView(
                    campus:
                        s.uri.queryParameters['campus'] ??
                        viewCampus() ??
                        'goa',
                    sem: s.uri.queryParameters['sem'] ?? '',
                  ),
            ),
          ],
        ),
        GoRoute(
          path: 'representatives',
          builder: (_, _) => const RepresentativesPage(),
        ),
      ],
    ),
  ],
  bare: {Routes.representatives: (_, _) => const RepresentativesPage()},
);

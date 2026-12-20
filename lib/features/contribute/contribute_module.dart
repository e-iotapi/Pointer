import 'package:cgpa_calculator/features/contribute/leaderboard_page.dart';
import 'package:cgpa_calculator/features/contribute/contribute_pages.dart'
    deferred as pages;
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

final _lib = DeferredLib(() => pages.loadLibrary());

/// Contributing links, the leaderboard, and their More cards.
final contributeModule = FeatureModule(
  id: 'contribute',
  lib: _lib,
  // More shows the board and my contributor state on open.
  dataJobs:
      (c) => [
        if (leaderboardStore case final lb?)
          DataJob(
            'contribute:leaderboard',
            2,
            () => lb.of(c.campus),
            markerPath: Paths.leaderboard,
          ),
        DataJob('contribute:mine', 2, loadMyContrib),
      ],
  moreRoutes: [
    GoRoute(path: 'leaderboard', builder: (_, _) => const LeaderboardPage()),
    GoRoute(
      path: 'contribute',
      builder: (_, _) => _lib.page(() => pages.ContributePage()),
      routes: [
        GoRoute(
          path: 'apply',
          builder: (_, _) => _lib.page(() => pages.ApplyPage()),
        ),
        GoRoute(
          path: 'add',
          builder:
              (_, s) => _lib.page(
                () => pages.AddPage(
                  course: s.uri.queryParameters['course'] == '1',
                ),
              ),
        ),
        GoRoute(
          path: 'edit/:id',
          builder:
              (_, s) =>
                  _lib.page(() => pages.EditPage(id: s.pathParameters['id']!)),
        ),
      ],
    ),
  ],
  moreEntries: [
    MoreEntry(
      id: 'contribute',
      order: 30,
      // Shown once the person has applied or been approved.
      visible:
          () =>
              contribState.value != ContribState.none &&
              contribState.value != ContribState.declined,
      rebuildOn: contribState,
      builder:
          (context) => MoreCard(
            icon: Icons.volunteer_activism_outlined,
            title: 'Contribute',
            subtitle:
                contribState.value == ContribState.applied
                    ? 'Your application is with your president'
                    : 'Add links and see where they stand',
            onTap: () => openRoute(context, Routes.contribute),
          ),
    ),
    MoreEntry(
      id: 'leaderboard',
      order: 40,
      tourId: 'more.leaderboard',
      builder: (_) => const LeaderboardCard(),
    ),
  ],
  bare: {
    Routes.contribute: (_, _) => _lib.page(() => pages.ContributePage()),
    Routes.contributeApply: (_, _) => _lib.page(() => pages.ApplyPage()),
    Routes.contributeAdd:
        (u, _) => _lib.page(
          () => pages.AddPage(course: u.queryParameters['course'] == '1'),
        ),
  },
);

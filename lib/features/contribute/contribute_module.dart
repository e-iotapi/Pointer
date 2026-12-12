import 'package:cgpa_calculator/features/contribute/leaderboard_page.dart';
import 'package:cgpa_calculator/features/contribute/apply_page.dart';
import 'package:cgpa_calculator/features/contribute/contribute_page.dart';
import 'package:cgpa_calculator/features/contribute/add_page.dart';
import 'package:cgpa_calculator/features/contribute/edit_page.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/shared/sheets/more_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Contributing links, the leaderboard, and their More cards.
final contributeModule = FeatureModule(
  id: 'contribute',
  moreRoutes: [
    GoRoute(path: 'leaderboard', builder: (_, _) => const LeaderboardPage()),
    GoRoute(
      path: 'contribute',
      builder: (_, _) => const ContributePage(),
      routes: [
        GoRoute(path: 'apply', builder: (_, _) => const ApplyPage()),
        GoRoute(
          path: 'add',
          builder:
              (_, s) => AddPage(course: s.uri.queryParameters['course'] == '1'),
        ),
        GoRoute(
          path: 'edit/:id',
          builder: (_, s) => EditPage(id: s.pathParameters['id']!),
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
    Routes.contribute: (_, _) => const ContributePage(),
    Routes.contributeApply: (_, _) => const ApplyPage(),
    Routes.contributeAdd:
        (u, _) => AddPage(course: u.queryParameters['course'] == '1'),
  },
);

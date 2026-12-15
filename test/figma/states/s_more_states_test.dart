// With FIGMA_OUT set, draws the More screen's states no other test exports:
// the Contribute card (applied, approved), opened from a route (back button)
// and without a campus. Stems: s_more__<state>_<mode>_<width>.
// The applied test runs first and clears the cached request afterwards.
import 'dart:async';

import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/contrib/contributor_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/features/more/more_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_data.dart';
import '../../helpers/figma_frames.dart';
import '../../helpers/fonts.dart';

void main() {
  setUpAll(() async {
    if (figmaOut == null) return;
    await loadAppFonts();
    await seedAll();
  });
  tearDown(() => contribState.value = ContribState.none);

  Future<void> draw(
    WidgetTester t,
    String stem, {
    Widget Function()? screen,
    String? expectText,
  }) async {
    final e = await renderScreen(
      t,
      stem,
      screen ?? () => const MorePage(),
      open: (t) async {
        if (expectText != null) {
          expect(find.textContaining(expectText), findsOneWidget);
        }
      },
    );
    expect(e, isEmpty);
  }

  testWidgets('s_more contribute_applied', (t) async {
    if (figmaOut == null) return;
    // A pending request for the student's own department, as apply() writes
    // it. The 5-minute cache of "my request" is cleared again afterwards.
    final dept = myContribDept()!;
    final doc = sharedDb
        .collection('contributorRequests')
        .doc('goa|$dept|$studentEmail');
    await t.runAsync(
      () => doc.set({
        'name': 'Priya Sharma',
        'email': studentEmail,
        'campus': 'goa',
        'dept': dept,
        'status': 'pending',
        'createdAt': DateTime(2026, 9, 20).millisecondsSinceEpoch,
      }),
    );
    // Read once in real time: a cache write started by the screen stalls
    // under fake time.
    await t.runAsync(
      () => ContributorStore(
        RoleStore(sharedDb, me: studentEmail, myName: 'Priya Sharma'),
      ).myRequest('goa', dept),
    );
    addTearDown(() async {
      await doc.delete();
      // Hive updates memory at once; its disk write would stall under fake time.
      unawaited(forget('cr|'));
    });
    await draw(
      t,
      's_more__contribute_applied',
      expectText: 'Your application is with your president',
    );
  });

  testWidgets('s_more contribute_approved', (t) async {
    if (figmaOut == null) return;
    await draw(
      t,
      's_more__contribute_approved',
      // A live contributor grant, which the app reads at sign-in.
      screen: () {
        myRoles.value = MyRoles(email: studentEmail, contributor: true);
        return const MorePage();
      },
      expectText: 'Add links and see where they stand',
    );
  });

  testWidgets('s_more pushed_with_back', (t) async {
    if (figmaOut == null) return;
    await draw(
      t,
      's_more__pushed',
      screen:
          () => Navigator(
            pages: const [
              MaterialPage<void>(child: SizedBox()),
              MaterialPage<void>(child: MorePage()),
            ],
            onDidRemovePage: (_) {},
          ),
    );
  });

  testWidgets('s_more no_campus', (t) async {
    if (figmaOut == null) return;
    final was = AppSettings.instance.campus;
    addTearDown(() => AppSettings.instance.campus = was);
    AppSettings.instance.campus = null;
    await draw(t, 's_more__no_campus');
  });
}

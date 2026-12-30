// Contributors page: requests, contributors, links, activity, the reason
// sheet, the revoke dialog.
//
//   SHOTS_DIR=/some/dir flutter test test/ui/uifix_b_approvals_test.dart
@Tags(['ui_render'])
library;

import 'package:cgpa_calculator/admin/approvals.dart';
import 'package:cgpa_calculator/core/contrib/contributor_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    final now = DateTime.now();
    for (final (email, name) in [
      (cr2Email, 'Asha Rao'),
      ('f20230002@goa.bits-pilani.ac.in', 'Dev Shah'),
    ]) {
      await ContributorStore(
        RoleStore(sharedDb, me: email, myName: name),
      ).apply('goa', 'CS');
    }
    await sharedDb.collection('pending').doc('goa|CS').set({
      'batches': {
        'b1': {
          'email': studentEmail,
          'username': 'quietfalcon42',
          'at': now.subtract(const Duration(days: 4)),
          'links': {
            'a': {'title': 'Lecture notes, weeks 1–6', 'url': 'https://x.co/a'},
            'b': {'title': 'Past quizzes', 'url': 'https://x.co/b'},
            'c': {'title': 'Slides 7–12', 'url': 'https://x.co/c'},
          },
        },
        'b2': {
          'email': 'f20230002@goa.bits-pilani.ac.in',
          'username': 'bitsbyte',
          'at': now.subtract(const Duration(days: 13)),
          'links': {
            'd': {'title': 'Old slides', 'url': 'https://x.co/d'},
          },
        },
      },
    });
    for (final (i, (who, name, what)) in [
      ('ramesh@goa.bits-pilani.ac.in', 'ramesh_menon', 'Submitted “Lecture notes” to CS'),
      ('ramesh@goa.bits-pilani.ac.in', 'ramesh_menon', 'Approved “Past quizzes”'),
      ('f20230002@goa.bits-pilani.ac.in', 'bitsbyte', 'Submitted “Old slides” to CS'),
    ].indexed) {
      await sharedDb.collection('contributorLog').add({
        'actor': {'email': 'p@goa.bits-pilani.ac.in', 'name': 'Priya Nair', 'role': 'dept'},
        'summary': what,
        'path': 'resources/x$i',
        'campus': 'goa',
        'dept': 'CS',
        'subject': who,
        'subjectName': name,
        'at': Timestamp.fromDate(now.subtract(Duration(days: 3 - i))),
      });
    }
    await sharedDb
        .collection('grants')
        .doc(grantId(GrantRole.contributor, 'goa', 'CS', 'ramesh@goa.bits-pilani.ac.in'))
        .set(
          Grant(
            role: GrantRole.contributor,
            email: 'ramesh@goa.bits-pilani.ac.in',
            name: 'ramesh_menon',
            campus: 'goa',
            scope: 'CS',
            dept: 'CS',
            active: true,
            expiresAt: now.add(const Duration(days: 300)),
            grantedAt: DateTime(now.year, 8, 3),
          ).toMap(),
        );
  });

  Future<void> tapText(WidgetTester t, String s) async {
    await t.tap(find.textContaining(s).first);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('b_approvals_hub', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_hub',
      () => const ContributorsPage(),
      who: As.president2,
    );
    expectRender('b_approvals_hub', errors, const {});
  });

  testWidgets('b_approvals_confirm', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_confirm',
      () => const ApplicationsPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
      open: (t) => tapText(t, 'Reject all'),
    );
    expectRender('b_approvals_confirm', errors, const {});
  });

  testWidgets('b_approvals_reject_reason', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_reject_reason',
      () => const ApplicationsPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
      open: (t) async {
        await tapText(t, 'Reject all');
        // `.last`: the dialog's button; `.first` is the page's, behind the barrier.
        await t.tap(find.text('Reject all').last);
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Reject 2 applications'), findsOneWidget, reason: 'the Reason sheet did not open');
      },
    );
    expectRender('b_approvals_reject_reason', errors, const {});
  });

  testWidgets('b_approvals', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals',
      () => const ApplicationsPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
    );
    expectRender('b_approvals', errors, const {});
  });

  testWidgets('b_approvals_links', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_links',
      () => const ContribLinksPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
    );
    expectRender('b_approvals_links', errors, const {});
  });

  testWidgets('b_approvals_reason', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_reason',
      () => const ContribLinksPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
      open: (t) => t.tap(find.text('Reject').first).then((_) => t.pump(const Duration(milliseconds: 400))),
    );
    expectRender('b_approvals_reason', errors, const {});
  });

  testWidgets('b_approvals_contributors', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_contributors',
      () => const ContribListPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
    );
    expectRender('b_approvals_contributors', errors, const {});
  });

  testWidgets('b_approvals_revoke', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_revoke',
      () => const ContribListPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
      open: (t) => tapText(t, 'Revoke'),
    );
    expectRender('b_approvals_revoke', errors, const {});
  });

  testWidgets('b_approvals_activity_off', (t) async {
    final errors = await renderScreen(
      t,
      'b_approvals_activity_off',
      () => const ContribLogPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
    );
    expectRender('b_approvals_activity_off', errors, const {});
  });

  testWidgets('b_approvals_activity', (t) async {
    contribLogOn = true;
    addTearDown(() => contribLogOn = false);
    final errors = await renderScreen(
      t,
      'b_approvals_activity',
      () => const ContribLogPage(campus: 'goa', dept: 'CS'),
      who: As.president2,
    );
    expectRender('b_approvals_activity', errors, const {});
  });
}

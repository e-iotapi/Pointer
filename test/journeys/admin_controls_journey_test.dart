@Tags(['journey'])
library;

// Controls and the maintain screens, for each persona: what they open,
// what they post, and where every route they may not use sends them.
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// Opens each of [routes] and asserts the redirect lands on Home.
Future<void> expectDenied(JourneyHarness h, List<String> routes) async {
  for (final r in routes) {
    await h.step('denied $r', () => h.go(r));
    h.expectRoute('/home');
  }
}

/// Opens each of [routes] and asserts it stays there.
Future<void> expectAllowed(JourneyHarness h, List<String> routes) async {
  for (final r in routes) {
    await h.step('open $r', () => h.go(r));
    h.expectRoute(r);
  }
}

void main() {
  journeyTest('owner: Controls, notices, open as, roles, maintain', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'admin-controls',
      as: As.owner,
      initialRoute: '/admin',
    );
    h.expectRoute('/admin');
    h.expectVisible('Controls');

    await h.step('open Notices from Controls', () => h.tapText('Notices'));
    h.expectRoute('/admin/notices');
    await h.step('post a notice to Goa', () async {
      await h.tapText('Goa');
      await h.enterText(
        h.fieldWithHint('Timetable is out'),
        'Labs move to Block C',
      );
      await h.enterText(
        h.fieldWithHint('What students should know'),
        'From Monday, all CS labs run in C-301.',
      );
      await h.tapText('Post notice');
      h.expectVisible('Post this notice?');
      await h.tapText('Post');
    });
    h.check('the notice was written', () {
      expect(
        h.db.writesTo(RegExp('notices')),
        isNotEmpty,
        reason: '${h.db.summary()}',
      );
    });

    await h.step('open Roles', () => h.go('/admin/roles'));
    h.expectVisible('Course manager');
    await h.step('open the CR role', () => h.tapText('Course manager'));
    h.expectRoute(RegExp(r'^/admin/roles/.+'));

    await expectAllowed(h, ['/maintain/goa/ELEC']);
    h.expectVisible('Your department');
    await h.step('open department resources', () => h.tapText('Resources'));
    h.expectRoute('/maintain/goa/ELEC/resources');

    await expectAllowed(h, ['/maintain/goa/course/CS%20F372']);
    h.expectVisible('COURSE MANAGER');
    await h.step('save a course average', () async {
      await h.enterText(h.fieldUnder('OUT OF 100'), '64');
      await h.tapText('Save');
    });
    h.check('the offering was written', () {
      expect(
        h.db.writesTo(RegExp('offerings|courses/')),
        isNotEmpty,
        reason: '${h.db.summary()}',
      );
    });

    await expectAllowed(h, ['/admin/open-as']);
    await h.step('open Pointer as a student', () => h.tapText('Student'));
    h.check('viewing as a student', () => expect(viewAs.value, isNotNull));
  });

  journeyTest('admin: Controls and notices, not owner-only pages', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'admin-controls',
      as: As.admin,
      initialRoute: '/admin',
    );
    h.expectRoute('/admin');
    await expectAllowed(h, ['/admin/notices', '/admin/roles', '/admin/people']);
    await expectDenied(h, ['/admin/owners', '/admin/open-as']);
  });

  journeyTest('student: every staff route redirects Home', (t) async {
    final h = await JourneyHarness.boot(t, flow: 'admin-controls');
    await expectDenied(h, [
      '/admin',
      '/admin/people',
      '/admin/owners',
      '/admin/notices',
      '/admin/open-as',
      '/roles',
      '/campus',
      '/maintain/goa/ELEC',
      '/maintain/goa/course/CS%20F372',
    ]);
    h.check('no Firestore writes', () => expect(h.db.recorded, isEmpty));
  });

  journeyTest('president: notices and own department only', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'admin-controls',
      as: As.president,
    );
    await expectAllowed(h, ['/admin/notices', '/maintain/goa/ELEC']);
    h.expectVisible('Your department');
    await expectDenied(h, ['/admin/owners', '/admin/open-as']);
  });

  journeyTest('cr: own course only, no notices', (t) async {
    final h = await JourneyHarness.boot(t, flow: 'admin-controls', as: As.cr);
    await expectAllowed(h, ['/maintain/goa/course/CS%20F372']);
    h.expectVisible('COURSE MANAGER');
    await expectDenied(h, ['/admin/notices', '/maintain/goa/ELEC']);
  });
}

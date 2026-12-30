@Tags(['journey'])
library;

// More hub to Resources: search, open a degree, bookmark a link and find it
// in Bookmarked after a reload. Contribute's course search keeps what was
// typed. Representatives lists the CR, and Volunteer writes an offer.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  journeyTest('resources: search, bookmark, persistence', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'resources',
      initialRoute: '/more',
    );
    h.expectRoute('/more');
    await h.step('open Resources from More', () => h.tapText('Resources'));
    h.expectRoute('/more/resources');
    // The contribute prompt shows once per app open.
    await h.step('dismiss the contribute prompt', () => h.tapText('Not now'));
    h.expectAbsent('Not now');

    await h.step('search', () async {
      await h.enterText(find.byType(EditableText).first, 'OS lab');
    });
    h.expectVisible('OS lab sheets');
    await h.step('clear the search', () async {
      await h.enterText(find.byType(EditableText).first, '');
    });

    await h.step('open A7', () => h.tapText('B.E. Computer Science'));
    h.expectVisible('OS lab sheets');
    await h.step('bookmark the link', () => h.tap(find.byTooltip('Bookmark')));
    h.check('bookmark shows as set', () {
      expect(find.byTooltip('Bookmark'), findsNothing);
    });

    await h.reload();
    await h.step('open Bookmarked', () => h.go('/more/resources/bookmarked'));
    h.expectRoute('/more/resources/bookmarked');
    h.expectVisible('OS lab sheets');
  });

  journeyTest('contribute: course search keeps typed text', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'contribute',
      initialRoute: '/more/contribute/add',
    );
    h.expectRoute('/more/contribute/add');
    await h.step('switch to a course', () => h.tapText('A course'));
    h.expectVisible('COURSE · ANY ON CAMPUS');
    final search = find.descendant(
      of: find.ancestor(
        of: find.text('Search a course'),
        matching: find.byType(TextField),
      ),
      matching: find.byType(EditableText),
    );
    await h.step('type a course code', () => h.enterText(search, 'CS F37'));
    h.check('the typed text stays after the screen settles', () {
      expect(t.widget<EditableText>(search).controller.text, 'CS F37');
    });
    h.expectVisible('Add links');
  });

  journeyTest('representatives: CR listed, volunteer for a course', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'representatives',
      initialRoute: '/more/representatives',
    );
    h.expectRoute('/more/representatives');
    final cr = find.textContaining('Arjun Rao');
    await h.scrollTo(cr);
    h.check('CS F372 lists its CR', () => expect(cr, findsWidgets));
    h.expectVisible('Rohan Deshpande');
    await h.step('volunteer as CR', () => h.tap(find.text('Volunteer').first));
    h.expectVisible('Withdraw');
    h.check('the offer was written', () {
      expect(
        h.db.writesTo('volunteers/'),
        isNotEmpty,
        reason: '${h.db.summary()}',
      );
    });
    await h.reload();
    h.expectVisible('Withdraw');
  });
}

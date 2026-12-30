@Tags(['journey'])
library;

// Reviews: search the course list, open CS F372, sort and search its
// reviews, then write one through the form; the batch it commits is
// recorded for the rules replay and the review is there after a reload.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _low =
    'Reported as naming an instructor rather than describing the course.';
const _high = 'Heavy, but you come out knowing how an OS schedules.';
const _mine =
    'Start the kernel assignments the week they are out; the '
    'scheduling one takes longer than it looks.';

double _y(String text) =>
    find.text(text).evaluate().isEmpty
        ? double.infinity
        : (find.text(text).evaluate().first.renderObject! as RenderBox)
            .localToGlobal(Offset.zero)
            .dy;

void main() {
  journeyTest('reviews: search, sort, filter, write a review', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'reviews',
      initialRoute: '/more/reviews',
    );
    h.expectRoute('/more/reviews');
    h.expectVisible('Your reviews · 0');

    await h.step('search the courses', () async {
      await h.enterText(h.fieldWithHint('Course or professor'), 'Electrical');
    });
    h.expectVisible('EEE F211 · Electrical Machines');
    h.expectAbsent('BITS F112 · Technical Report Writing');

    await h.step('open CS F372', () => h.go('/more/reviews/CS%20F372'));
    h.expectRoute('/more/reviews/CS%20F372');
    h.expectVisible('All years · 3 of 3 reviews');

    await h.step('sort Lowest first', () => h.tapText('Lowest'));
    h.check('2-star review first', () => expect(_y(_low), lessThan(_y(_high))));
    await h.step('sort Highest first', () => h.tapText('Highest'));
    h.check('5-star review first', () => expect(_y(_high), lessThan(_y(_low))));

    await h.step('search the reviews', () async {
      await h.enterText(h.fieldWithHint('Search reviews'), 'schedules');
    });
    h.expectVisible(_high);
    h.expectAbsent(_low);
    await h.step('clear filters', () => h.tapText('Clear filters'));
    h.expectVisible(_low);

    await h.step('write a review', () async {
      await h.tapText('Review CS F372');
      h.expectVisible('Your review');
      await h.tap(find.bySemanticsLabel('4 of 5 stars'));
      await h.tapText('Yes');
      await h.enterText(find.byType(EditableText).last, _mine);
      await h.tapText('Post review');
    });
    h.check('the review batch was recorded', () {
      final w = h.db.writesTo(RegExp(r'reviews/'));
      expect(w, isNotEmpty);
      expect(
        w.any((x) => (x['data'] as Map?)?['text'] == _mine),
        isTrue,
        reason: '${h.db.summary()}',
      );
    });
    h.expectRoute('/more/reviews/CS%20F372');
    h.expectVisible(_mine);

    await h.reload();
    h.expectRoute('/more/reviews/CS%20F372');
    h.expectVisible(_mine);
  });
}

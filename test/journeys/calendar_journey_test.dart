@Tags(['journey'])
library;

// Calendar: Month with CS F372's dated marks, the Evals/Events filters,
// month paging, Week and Day, and the chosen view kept across a reload.
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'harness.dart';

void main() {
  journeyTest('calendar: views, filters, paging, persistence', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'calendar',
      initialRoute: '/calendar',
    );
    h.expectRoute('/calendar');
    h.expectVisible('Month');
    h.expectVisible('Next up');
    h.expectVisible('Mid Semester');
    h.expectVisible('Compre');

    await h.step(
      'Events only hides the evaluatives',
      () => h.tapText('Events'),
    );
    h.expectAbsent('Mid Semester');
    await h.step('Evals brings them back', () => h.tapText('Evals'));
    h.expectVisible('Mid Semester');
    await h.step('All', () => h.tapText('All'));
    h.expectVisible('Compre');

    final month = find.textContaining(RegExp(r'^[A-Z][a-z]{2} \d{4}$'));
    final before = (month.evaluate().first.widget as dynamic).data as String;
    await h.step(
      'next month',
      () => h.tap(find.bySemanticsLabel('Next month')),
    );
    h.check('the month label moved', () {
      final now = (month.evaluate().first.widget as dynamic).data as String;
      expect(now, isNot(before));
    });

    await h.step('Week view', () => h.tapText('Week'));
    h.expectVisible('Week of');
    h.check('view saved on the device', () {
      final saved = Hive.box(deviceBoxName).toMap().values.whereType<Map>();
      expect(saved.any((m) => m['view'] == 'week'), isTrue);
    });

    await h.reload();
    h.expectRoute('/calendar');
    h.expectVisible('Week of');

    await h.step('Day view', () => h.tapText('Day'));
    h.expectAbsent('Week of');
    await h.step('back to Month', () => h.tapText('Month'));
    h.expectVisible('Next up');
    h.check('no Firestore writes', () => expect(h.db.recorded, isEmpty));
  });
}

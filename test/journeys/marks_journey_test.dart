@Tags(['journey'])
library;

// Marks: from Home to CS F372's page, enter a Mid Semester mark, add a
// component of the student's own, see the secured total move, and find all
// of it again after a reload.
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// The stored mark of In-Lab Quiz's part [i].
double? quizMark(int i) =>
    evaluativesFor(
      takingId,
    ).firstWhere((e) => e.$2.name == 'In-Lab Quiz').$2.parts[i].marks;

void main() {
  journeyTest('marks: enter a mark, add a component, persistence', (t) async {
    final h = await JourneyHarness.boot(t, flow: 'marks');

    await h.step('pick 4 - 1 on Home', () => h.tapText('4 - 1'));
    h.expectVisible(takingTitle);
    await h.step('open the course', () => h.tapText(takingTitle));
    h.expectRoute('/course/CS%20F372');
    h.expectVisible('SECURED SO FAR');
    h.expectVisible('23.00');
    h.check('Quiz 5 not marked yet', () => expect(quizMark(4), isNull));

    // Best 4 of 6 quizzes at 4%: 1, 1, 0, 1 gives 3.00; a 1 for Quiz 5 makes
    // it 4.00. A one-mark official component is avoided here: see the
    // reported "Make … yours?" bug for a named single part.
    await h.step('enter 1 / 1 for Quiz 5', () async {
      await h.tapText('In-Lab Quiz');
      h.expectVisible('CS F372 · EDIT COMPONENT');
      // Unmarked, Part 5 is labelled "PART 5 · DROPPED" until it counts.
      final part5 = RegExp(r'^PART 5\b');
      await h.scrollTo(find.textContaining(part5));
      // Part 5's fields: name, then YOU.
      await h.enterText(h.fieldUnder(part5).at(1), '1');
      await h.tapText('Save');
    });
    h.expectRoute('/course/CS%20F372');
    h.expectAbsent('Make In-Lab Quiz yours?');
    h.check('mark stored', () => expect(quizMark(4), 1));
    h.expectVisible('24.00');

    await h.step('add a component of my own', () async {
      await h.tapText('Add evaluative');
      await h.enterText(h.fieldUnder('COMPONENT NAME'), 'Lab Viva');
      await h.enterText(h.fieldUnder('WEIGHT'), '5');
      await h.tapText('One mark');
      await h.enterText(h.fieldUnder('YOU'), '4');
      await h.enterText(h.fieldUnder('OUT OF'), '5');
      await h.tapText('Add component');
    });
    h.expectRoute('/course/CS%20F372');
    h.expectVisible('Lab Viva');
    h.check('component stored with its mark', () {
      final viva =
          evaluativesFor(
            takingId,
          ).where((e) => e.$2.name == 'Lab Viva').single.$2;
      expect(viva.weight, 5);
      expect(viva.parts.single.marks, 4);
      expect(viva.parts.single.outOf, 5);
    });
    h.expectVisible('28.00');

    await h.reload();
    h.expectRoute('/course/CS%20F372');
    h.check('marks survive the reload', () {
      expect(quizMark(4), 1);
      expect(
        evaluativesFor(takingId).where((e) => e.$2.name == 'Lab Viva'),
        hasLength(1),
      );
    });
    h.expectVisible('28.00');
    await h.scrollTo(find.text('Lab Viva'));
    h.expectVisible('Lab Viva');
    // Marks are personal (Hive, synced as users/{uid}): no shared writes.
    h.check('no Firestore writes', () => expect(h.db.recorded, isEmpty));
  });
}

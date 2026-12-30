@Tags(['journey', 'fuzz'])
library;

// Seeded add / grade / credits / repeat / delete / reload sequences on the
// student's courses. Grades go through Home's grade menu; the other edits
// through the storage calls Home's sheets use. After every action Home's
// SGPA, CGPA and credits must equal the tally functions over Hive, and a
// reload (every box closed and reopened) must give back the same courses.
import 'dart:math';

import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/widgets/course_row.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_menu.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'fuzz.dart';
import 'harness.dart';

enum Kind { add, grade, credits, repeat, delete, reload }

typedef Act = ({Kind kind, int a, int b, int c});

const _sems = ['1 - 1', '1 - 2', '2 - 1', '2 - 2', '3 - 1'];
const _pool = [
  ('MATH F211', 'Mathematics III'),
  ('CS F213', 'Object Oriented Programming'),
  ('CS F214', 'Logic in Computer Science'),
  ('EEE F111', 'Electrical Sciences'),
];
const _letters = ['A', 'A-', 'B', 'B-', 'C', 'C-', 'D', 'E', 'NC', 'GD'];
const _credits = [1.0, 2.0, 3.0, 4.0, 5.0];

Box<Course> get _box => Hive.box<Course>('coursesBox');

/// Stored courses in a fixed order, so an index picks the same one on every
/// run of the same sequence.
List<Course> _stored() =>
    _box.values.where((c) => _sems.contains(c.sem)).toList()
      ..sort((x, y) => '${x.sem}|${x.id}'.compareTo('${y.sem}|${y.id}'));

List<String> _snapshot() => [
  for (final c in _box.values)
    '${c.sem}|${c.id}|${c.credits}|${c.grade1}|${c.grade2}',
]..sort();

Act _gen(Random r, int i) => (
  kind: Kind.values[r.nextInt(Kind.values.length)],
  a: r.nextInt(1000),
  b: r.nextInt(1000),
  c: r.nextInt(1000),
);

String _show(Act x) => '${x.kind.name}(${x.a},${x.b},${x.c})';

/// Taps semester [sem]'s chip on Home when another one is showing.
Future<void> _showSem(JourneyHarness h, String sem) async {
  if (AppSettings.instance.sem == sem) return;
  await h.tapText(sem);
  h.check('Home shows $sem', () => expect(AppSettings.instance.sem, sem));
}

Future<void> _apply(JourneyHarness h, Act x) async {
  final stored = _stored();
  switch (x.kind) {
    case Kind.add:
      final (id, title) = _pool[x.a % _pool.length];
      await h.io(
        () => saveCourse(
          Course(
            title: title,
            id: id,
            credits: _credits[x.b % _credits.length],
            grade1: reversegradecalc(_letters[x.c % 8]),
            grade2: reversegradecalc(_letters[(x.c ~/ 8) % 8]),
            discipline: 'A7',
            sem: _sems[x.b % _sems.length],
            elective: 'CDC',
          ),
        ),
      );
    case Kind.grade:
      final c = stored[x.a % stored.length];
      await _showSem(h, c.sem);
      final letter = _letters[x.b % _letters.length];
      final value = reversegradecalc(letter);
      final want =
          c.grade1 == value && value != GradeCode.clr ? GradeCode.clr : value;
      final row = find.ancestor(
        of: find.text(c.title),
        matching: find.byType(CourseRow),
      );
      await h.scrollTo(row);
      await h.tap(
        find.descendant(
          of: row,
          matching: find.bySemanticsLabel(RegExp(r'^(Grade |No grade)')),
        ),
      );
      await h.tap(
        find.descendant(
          of: find.byType(GradeMenu),
          matching: find.text(letter.replaceAll('-', '−')),
        ),
      );
      h.check('grade menu saved $letter for ${c.id}', () {
        final now = _box.values.firstWhere(
          (s) => s.id == c.id && s.sem == c.sem,
        );
        expect(now.grade1, want);
      });
    case Kind.credits:
      final c = stored[x.a % stored.length];
      await h.io(
        () => saveCourse(c.copyWith(credits: _credits[x.b % _credits.length])),
      );
    case Kind.repeat:
      // The same course again in another semester: the tally counts its
      // latest letter-graded attempt once.
      final c = stored[x.a % stored.length];
      final sem = _sems.where((s) => s != c.sem).toList()[x.b % 4];
      await h.io(
        () => saveCourse(
          c.copyWith(sem: sem, grade1: reversegradecalc(_letters[x.c % 8])),
        ),
      );
    case Kind.delete:
      if (stored.length <= 2) return;
      await h.io(() => removeCourse(stored[x.a % stored.length]));
    case Kind.reload:
      final before = _snapshot();
      await h.reload();
      h.check('the courses survive the reload', () {
        expect(_snapshot(), before);
      });
  }
  // A pull's refresh: Home rebuilds from Hive.
  homeStale.value++;
}

void _invariant(JourneyHarness h) {
  final all = _box.values;
  final d = AppSettings.instance.discipline;
  final sem = AppSettings.instance.sem;
  final after =
      semestersFor(d).skipWhile((s) => s != sem).where((s) => s != sem).toSet();
  final term = semesterTally(
    all,
    sem: sem,
    discipline: d,
    profile: Profile.actual,
  );
  final overall = cumulativeTally(
    all,
    discipline: d,
    profile: Profile.actual,
    leaveOut: after,
  );
  h.check('Home figures equal the tally for $sem', () {
    expect(find.text(formatGpa(term)), findsWidgets, reason: 'SGPA');
    expect(find.text(formatGpa(overall)), findsWidgets, reason: 'CGPA');
    expect(
      find.text('${formatCredits(term.shownCredits)} credits · $sem'),
      findsOneWidget,
    );
    expect(
      find.text('${formatCredits(overall.shownCredits)} credits'),
      findsWidgets,
    );
  });
}

void main() {
  test('shrink: cuts a failing sequence down to the pair that fails', () async {
    final runs = <List<int>>[];
    final min = await shrink<int>([for (var i = 0; i < 20; i++) i], (c) async {
      runs.add(c);
      return c.contains(3) && c.contains(17);
    });
    expect(min, [3, 17]);
    expect(runs.length, lessThanOrEqualTo(40));
  });

  journeyTest('fuzz: CGPA always equals the tally and survives reloads', (
    t,
  ) async {
    await runFuzz<Act>(
      flow: 'fuzz-cgpa',
      seed: fuzzSeed(20261230),
      steps: fuzzSteps(14),
      gen: _gen,
      describe: _show,
      execute: (acts) async {
        final h = await JourneyHarness.boot(t, flow: 'fuzz-cgpa');
        _invariant(h);
        for (final (i, x) in acts.indexed) {
          await h.step('#$i ${_show(x)}', () => _apply(h, x));
          _invariant(h);
        }
      },
    );
  });
}

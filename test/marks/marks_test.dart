import 'dart:io';
import 'dart:ui' as ui;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/calendar/calendar_controller.dart';
import 'package:cgpa_calculator/features/marks/add_evaluative_page.dart';
import 'package:cgpa_calculator/features/marks/marks_format.dart';
import 'package:cgpa_calculator/features/marks/course_setup_page.dart';
import 'package:cgpa_calculator/features/marks/marks_page.dart';
import 'package:cgpa_calculator/features/marks/widgets/divergence.dart';
import 'package:cgpa_calculator/features/semester/edit_course_sheet.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/widgets/course_row.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
// For a record in the format written before averages existed.
// ignore: implementation_imports
import 'package:hive_ce/src/binary/binary_reader_impl.dart';
// ignore: implementation_imports
import 'package:hive_ce/src/binary/binary_writer_impl.dart';

import '../helpers/fake_data.dart' show takingId, takingOffering;
import '../helpers/fonts.dart';

EvalPart _p(String n, double? m, double o, [String? d]) =>
    EvalPart(name: n, marks: m, outOf: o, date: d);

// The spreadsheet's components (parts reconstructed to give its figures).
Evaluative _assignment0() => Evaluative(
  courseId: 'CS F372',
  name: 'Assignment 0',
  weight: 6,
  parts: [_p('Breaking System', 2, 2), _p('Shell', 4, 4)],
);
Evaluative _kernel() => Evaluative(
  courseId: 'CS F372',
  name: 'Kernel Assignments',
  weight: 20,
  countBest: 2,
  parts: [
    _p('CPU Scheduling', 8, 10),
    _p('Memory Management', 6, 10),
    _p('Concurrency', 3, 10),
  ],
);
Evaluative _evalLabs() => Evaluative(
  courseId: 'CS F372',
  name: 'Eval Labs',
  weight: 15,
  countBest: 3,
  parts: [
    _p('Lab 1', 1, 5, '2026-09-08'),
    _p('Lab 2', 0.92, 5, '2026-10-06'),
    _p('Lab 3', 0.84, 5, '2026-10-27'),
    _p('Lab 4', 0.5, 5, '2026-11-17'),
  ],
);
Evaluative _quiz() => Evaluative(
  courseId: 'CS F372',
  name: 'In-Lab Quiz',
  weight: 4,
  countBest: 4,
  parts: [
    for (final (i, m) in [4.0, 3.0, 3.0, 3.0, 2.0, 1.0].indexed)
      _p('Quiz ${i + 1}', m, 5, '2026-0${8 + i ~/ 3}-1${i % 3}'),
  ],
);
Evaluative _single(String n, double w, [double? m]) => Evaluative(
  courseId: 'CS F372',
  name: n,
  weight: w,
  parts: [_p('', m, 100)],
);

List<Evaluative> get _sheet => [
  _assignment0(),
  _kernel(),
  _evalLabs(),
  _quiz(),
  _single('Mid Semester', 25),
  _single('Compre', 30),
];

final _os = Course(
  title: 'Operating Systems',
  id: 'CS F372',
  credits: 3,
  grade1: 9,
  grade2: GradeCode.clr,
  discipline: 'A7',
  sem: '4 - 1',
  elective: 'CDC2',
);

void main() {
  group('marks maths', () {
    test('each component as the spreadsheet shows it', () {
      String f(Evaluative e) => contribution(e)!.toStringAsFixed(2);
      expect(f(_assignment0()), '6.00');
      expect(f(_kernel()), '14.00');
      expect(f(_evalLabs()), '2.76');
      expect(f(_quiz()), '2.60');
      expect(droppedParts(_kernel()).single.name, 'Concurrency');
    });

    test('running total is the sum of the components, over 45 graded', () {
      final s = MarksSummary(_sheet, null);
      expect(s.gradedWeight, 45);
      // 6 + 14 + 2.76 + 2.60. 11.36 would leave out Kernel.
      expect(s.secured.toStringAsFixed(2), '25.36');
      expect(contribution(_single('Mid Semester', 25)), isNull);
    });

    test('scaling derives from the parts, not a fixed divisor', () {
      final k = _kernel()..parts[0].outOf = 20; // 8/20 now
      // Best two by ratio: 6/10 and 3/10 vs 8/20 → 6/10 + 8/20.
      expect(contribution(k), closeTo((6 + 8) / (10 + 20) * 20, 1e-9));
    });

    test('a blank part scores zero once any part has a mark', () {
      final all = Evaluative(
        courseId: 'X',
        name: 'Quiz',
        weight: 45,
        parts: [_p('a', 11.26, 20), _p('b', null, 25)],
      );
      // 11.26 / 45, not 11.26 / 20.
      expect(contribution(all), closeTo(11.26, 1e-9));
      // Best-of drops the blank first.
      final best = Evaluative(
        courseId: 'X',
        name: 'Quiz',
        weight: 10,
        countBest: 2,
        parts: [_p('a', 5, 10), _p('b', null, 10), _p('c', 8, 10)],
      );
      expect(countedParts(best).map((p) => p.name), ['c', 'a']);
      expect(droppedParts(best).single.name, 'b');
      expect(contribution(best), closeTo(6.5, 1e-9));
    });

    test('an evaluative with no marks at all stays ungraded', () {
      final e = Evaluative(
        courseId: 'X',
        name: 'Quiz',
        weight: 10,
        parts: [_p('a', null, 10), _p('b', null, 10)],
      );
      expect(isGraded(e), isFalse);
      expect(contribution(e), isNull);
      expect(droppedParts(e), isEmpty);
      final s = MarksSummary([e], CourseConfig(courseId: 'X'));
      expect((s.secured, s.gradedWeight), (0.0, 0.0));
    });

    test('averages: typed beats derived, derived is the parts summed', () {
      final e = Evaluative(
        courseId: 'X',
        name: 'Quiz',
        weight: 10,
        parts: [
          _p('a', 7, 10)..average = 6,
          _p('b', 9, 10)..average = 7.5,
          _p('c', null, 10),
        ],
      );
      expect(componentAverage(e), (value: 13.5, derived: true));
      // Your marks over the same parts: 16 against 13.5.
      expect(componentDelta(e), closeTo(2.5, 1e-9));
      e.average = 20;
      expect(componentAverage(e), (value: 20.0, derived: false));
      expect(componentDelta(e), closeTo(-4, 1e-9));
      expect(resolve(null, () => null), isNull);
    });

    test('duplicate copies structure, never marks, and bumps the number', () {
      final e = Evaluative(
        courseId: 'X',
        name: 'Quiz 1',
        weight: 10,
        countBest: 1,
        average: 5,
        parts: [
          EvalPart(name: 'Lab 9', marks: 4, outOf: 5, date: '2026-09-01'),
        ],
      );
      final d = duplicateEvaluative(e);
      expect(d.name, 'Quiz 2');
      expect((d.weight, d.countBest, d.average), (10.0, 1, null));
      expect(d.parts.single.name, 'Lab 9');
      expect(d.parts.single.outOf, 5);
      expect(d.parts.single.marks, isNull);
      expect(d.parts.single.date, isNull);
      expect(nextName('Midsem'), 'Midsem 2');
      expect(nextName('Lab 9'), 'Lab 10');
    });

    test('default components skip projects, PS, theses and seminars', () {
      expect(takesDefaultComponents('Operating Systems'), isTrue);
      for (final t in [
        'Design Project',
        'Practice School II',
        'Thesis',
        'Seminar',
        'Study Project',
        'Reading Course',
      ]) {
        expect(takesDefaultComponents(t), isFalse, reason: t);
      }
    });

    test('class delta is yours − average, and absent when unset', () {
      final cfg = CourseConfig(courseId: 'CS F372');
      expect(MarksSummary(_sheet, cfg).classDelta, isNull);
      cfg.classAverage = 23.8;
      expect(MarksSummary(_sheet, cfg).classDelta, closeTo(1.56, 1e-9));
      expect(MarksSummary([], cfg).classDelta, isNull);
    });

    test('total-marks mode rescales only the display', () {
      final s = MarksSummary([
        Evaluative(
          courseId: 'X',
          name: 'Labs',
          weight: 200,
          parts: [_p('', 160, 200)],
        ),
      ], CourseConfig(courseId: 'X', weighted: false, courseTotal: 300));
      expect(s.secured, 160);
      expect(s.shownSecured.toStringAsFixed(1), '53.3');
    });
  });

  group('storage and sync', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_marks');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      registerMarksAdapters();
      await Sync.openBoxes();
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
    });

    test('averages survive the box, a reopen and sync', () async {
      final e = Evaluative(
        courseId: 'X',
        name: 'Quiz',
        weight: 10,
        average: 12,
        parts: [_p('a', 7, 10)..average = 6.5, _p('b', null, 10)],
      );
      final key = await saveEvaluative(e);
      await Hive.box(marksBoxName).close();
      await Hive.openBox(marksBoxName);
      Evaluative back() => evaluativesFor('X').single.$2;
      expect(back().average, 12);
      expect(back().parts.map((p) => p.average), [6.5, null]);

      final snap = Sync.snapshot();
      await Hive.box(marksBoxName).clear();
      await Sync.apply(snap);
      expect(back().average, 12);
      expect(back().parts.first.average, 6.5);
      expect(evaluativesFor('X').single.$1, key);
    });

    test('a record saved before averages existed still reads', () {
      final registry = Hive as TypeRegistry;
      final w =
          BinaryWriterImpl(registry)
            ..writeString('X')
            ..writeString('Midsem')
            ..writeDouble(30)
            ..writeList([EvalPart(name: '', marks: 20, outOf: 60)])
            ..writeInt(0);
      final e = EvaluativeAdapter().read(
        BinaryReaderImpl(w.toBytes(), registry),
      );
      expect((e.name, e.weight, e.average), ('Midsem', 30.0, null));
      expect(e.parts.single.marks, 20);
    });

    test('default components are seeded once, never over data', () async {
      await seedDefaultComponents('CS F212', 'Database Systems');
      expect(
        evaluativesFor('CS F212').map((e) => e.$2.name),
        defaultComponents,
      );
      expect(evaluativesFor('CS F212').every((e) => e.$2.weight == 0), isTrue);
      await seedDefaultComponents('CS F212', 'Database Systems');
      expect(evaluativesFor('CS F212'), hasLength(4));

      await saveConfig(CourseConfig(courseId: 'CS F213'));
      await seedDefaultComponents('CS F213', 'Object Oriented Programming');
      expect(evaluativesFor('CS F213'), isEmpty);
      await seedDefaultComponents('BITS F421T', 'Thesis');
      expect(evaluativesFor('BITS F421T'), isEmpty);
    });

    test('removeCourse deletes the row it was read from', () async {
      final courses = Hive.box<Course>('coursesBox');
      await courses.put('gone', _os);
      await removeCourse(courses.get('gone')!);
      expect(courses.containsKey('gone'), isFalse);
      await courses.put(_os.id, _os);
      await removeCourse(_os.copyWith());
      expect(courses.containsKey(_os.id), isFalse);
    });

    test('Ongoing survives a sync round trip', () async {
      final courses = Hive.box<Course>('coursesBox');
      await courses.put('x', _os.withGrade(1, GradeCode.ongoing));
      final snap = Sync.snapshot();
      await courses.clear();
      await Sync.apply(snap);
      expect(courses.get('x')!.grade1, GradeCode.ongoing);
    });

    test(
      'evaluatives and config survive the box and a sync round trip',
      () async {
        for (final e in _sheet) {
          await saveEvaluative(e);
        }
        await saveConfig(CourseConfig(courseId: 'CS F372', classAverage: 23.8));
        expect(summaryFor('CS F372').secured.toStringAsFixed(2), '25.36');
        expect(classDeltas()['CS F372'], closeTo(1.56, 1e-9));

        final snap = Sync.snapshot(); // must not throw: JSON-safe only
        await Hive.box(marksBoxName).clear();
        expect(summaryFor('CS F372').evaluatives, isEmpty);
        await Sync.apply(snap);
        expect(summaryFor('CS F372').secured.toStringAsFixed(2), '25.36');
        expect(
          evaluativesFor('CS F372').map((e) => e.$2.name).first,
          'Assignment 0',
        );
        expect(evaluativesFor('CS F372')[2].$2.parts.first.date, '2026-09-08');

        // Grades for the compare-only profiles ride along too.
        final courses = Hive.box<Course>('coursesBox');
        await courses.put('x', _os.withGrade(4, 8));
        final withMore = Sync.snapshot();
        await courses.clear();
        await Sync.apply(withMore);
        expect(courses.get('x')!.gradeFor(4), 8);
        expect(courses.get('x')!.gradeFor(1), _os.grade1);
      },
    );

    Future<void> pump(
      WidgetTester t,
      Widget w,
      Size size, [
      double s = 1,
    ]) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          builder:
              (c, child) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: TextScaler.linear(s)),
                child: child!,
              ),
          home: w,
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('empty course says No marks yet', (t) async {
      await pump(t, MarksPage(course: _os), const Size(390, 844));
      expect(find.text('No marks yet'), findsOneWidget);
      expect(find.textContaining('/ 0'), findsNothing);
      expect(find.textContaining('pending'), findsNothing);
    });

    testWidgets(
      'bin: Keep leaves the course, Delete removes it and goes back',
      (t) async {
        final removed = <String>[];
        await pump(
          t,
          Builder(
            builder:
                (c) => TextButton(
                  onPressed:
                      () => Navigator.of(c).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => MarksPage(
                                course: _os,
                                remove: (x) async => removed.add(x.id),
                              ),
                        ),
                      ),
                  child: const Text('home'),
                ),
          ),
          const Size(390, 844),
        );
        await t.tap(find.text('home'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Delete course'));
        await t.pumpAndSettle();
        expect(find.text('Remove this course?'), findsOneWidget);
        expect(
          find.text('CS F372 leaves 4 − 1, with its grades.'),
          findsOneWidget,
        );
        await t.tap(find.text('Keep'));
        await t.pumpAndSettle();
        expect(removed, isEmpty);
        expect(find.byType(MarksPage), findsOneWidget);
        await t.tap(find.byTooltip('Delete course'));
        await t.pumpAndSettle();
        await t.tap(find.text('Delete'));
        await t.pumpAndSettle();
        expect(removed, ['CS F372']);
        expect(find.byType(MarksPage), findsNothing);
        expect(find.text('home'), findsOneWidget);
      },
    );

    testWidgets('eyebrow is upper case', (t) async {
      await pump(t, MarksPage(course: _os), const Size(390, 844));
      expect(find.text('CS F372 · 3 CREDITS'), findsOneWidget);
    });

    testWidgets('diverged: YOURS line always, the amber card names it', (
      t,
    ) async {
      var reviewed = 0, kept = 0;
      Widget card(List<String> changed) => Scaffold(
        body: DivergedCard(
          yours: const ['Mid Semester'],
          changed: changed,
          age: '2 days ago',
          body: 'The official Mid Semester is now 35%.',
          onReview: () => reviewed++,
          onKeepMine: () => kept++,
        ),
      );
      await pump(t, card(const []), const Size(390, 844));
      expect(find.text('YOURS'), findsOneWidget);
      expect(find.text('Review'), findsNothing);
      await pump(t, card(const ['Mid Semester']), const Size(390, 844));
      expect(
        find.text('OFFICIAL MID SEMESTER CHANGED · 2 DAYS AGO'),
        findsOneWidget,
      );
      await t.tap(find.text('Review'));
      await t.tap(find.text('Keep mine'));
      expect((reviewed, kept), (1, 1));
    });

    testWidgets('Make it mine returns true', (t) async {
      bool? mine;
      await pump(
        t,
        Builder(
          builder:
              (c) => TextButton(
                onPressed:
                    () async =>
                        mine = await confirmDivergence(
                          c,
                          name: 'Mid Semester',
                          change: 'Weight 25% → 30%',
                        ),
                child: const Text('open'),
              ),
        ),
        const Size(390, 844),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('Make Mid Semester yours?'), findsOneWidget);
      await t.tap(find.text('Make it mine'));
      await t.pumpAndSettle();
      expect(mine, isTrue);
    });

    testWidgets('Total marks shows the rescale', (t) async {
      await pump(t, CourseSetupPage(course: _os), const Size(390, 844));
      await t.tap(find.text('Total marks'));
      await t.pump();
      await t.enterText(find.byType(TextField).first, '300');
      await t.pump();
      expect(find.textContaining('shown out of 100'), findsOneWidget);
    });

    testWidgets('official shows the notice', (t) async {
      await pump(
        t,
        AddEvaluativePage(
          courseId: takingId,
          weighted: true,
          unassigned: 0,
          existing: _kernel(),
          existingKey: 'k',
          official: takingOffering(),
        ),
        const Size(390, 844),
      );
      expect(
        find.textContaining('Official component', findRichText: true),
        findsOneWidget,
      );
      await pump(
        t,
        AddEvaluativePage(
          courseId: 'CS F372',
          weighted: true,
          unassigned: 0,
          existing: _kernel(),
        ),
        const Size(390, 844),
      );
      expect(
        find.textContaining('Official component', findRichText: true),
        findsNothing,
      );
    });

    testWidgets('Best 2 of 3 counts two parts', (t) async {
      await pump(
        t,
        AddEvaluativePage(
          courseId: 'CS F372',
          weighted: true,
          unassigned: 0,
          existing: _kernel()..countBest = 0,
        ),
        const Size(390, 844),
      );
      final hero = find.text('THIS COMPONENT GIVES YOU');
      await t.scrollUntilVisible(
        hero,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('11.3', findRichText: true), findsOneWidget);
      await t.tap(find.text('Best 2 of 3'));
      await t.pump();
      expect(find.textContaining('14.0', findRichText: true), findsOneWidget);
    });

    testWidgets('copy adds the next part below', (t) async {
      await pump(
        t,
        AddEvaluativePage(
          courseId: 'CS F372',
          weighted: true,
          unassigned: 0,
          existing: _kernel(),
        ),
        const Size(390, 844),
      );
      expect(find.byTooltip('Remove part 4'), findsNothing);
      await t.tap(find.byTooltip('Duplicate part 1'));
      await t.pump();
      expect(find.byTooltip('Remove part 4'), findsOneWidget);
      final y = t.getTopLeft(find.text('CPU Scheduling 2')).dy;
      expect(y, greaterThan(t.getTopLeft(find.text('CPU Scheduling')).dy));
      expect(y, lessThan(t.getTopLeft(find.text('Memory Management')).dy));
    });

    testWidgets('a dropped part is marked DROPPED', (t) async {
      await pump(
        t,
        AddEvaluativePage(
          courseId: 'CS F372',
          weighted: true,
          unassigned: 0,
          existing: _kernel(),
        ),
        const Size(390, 844),
      );
      expect(find.text('PART 3 · DROPPED'), findsOneWidget);
      expect(find.text('PART 1 · DROPPED'), findsNothing);
    });

    testWidgets('the weight is the component\'s, not the course\'s', (t) async {
      await pump(
        t,
        const AddEvaluativePage(courseId: 'X', weighted: true, unassigned: 100),
        const Size(390, 844),
      );
      expect(find.text('WEIGHT'), findsOneWidget);
      expect(find.text('Weight of the course'), findsNothing);
    });

    testWidgets('a one-mark evaluative takes a date and reaches the calendar', (
      t,
    ) async {
      await pump(
        t,
        const AddEvaluativePage(courseId: 'X', weighted: true, unassigned: 100),
        const Size(390, 844),
      );
      // A new component opens on Several parts, like editing one.
      await t.tap(find.text('One mark'));
      await t.pump();
      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'Quiz');
      await t.enterText(fields.at(1), '10');
      // Name, weight, class average, marks, out of.
      await t.enterText(fields.at(4), '20');
      await t.pump();
      await t.tap(find.text('Date'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      final today = isoDate(DateTime.now());
      expect(find.text(shortDate(today)), findsOneWidget);

      await t.tap(find.byTooltip('Clear date'));
      await t.pump();
      expect(find.text('Date'), findsOneWidget);
      await t.tap(find.text('Date'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();

      await t.ensureVisible(find.text('Add component'));
      // The save writes to Hive, which needs real time.
      await t.runAsync(() async {
        await t.tap(find.text('Add component'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      final entries = calendarEntries(allEvaluatives());
      expect(entries.single.label, 'Quiz');
      expect(isoDate(entries.single.date), today);
    });

    testWidgets('each part of a several-part evaluative has a date field', (
      t,
    ) async {
      for (final (size, scale) in const [
        (Size(390, 844), 1.0),
        (Size(320, 640), 2.0),
      ]) {
        await pump(
          t,
          const AddEvaluativePage(
            courseId: 'X',
            weighted: true,
            unassigned: 100,
          ),
          size,
          scale,
        );
        await t.tap(find.text('Several parts'));
        await t.pumpAndSettle();
        final date = find.text('Date');
        await t.scrollUntilVisible(
          find.text('Part 2 name'),
          200,
          scrollable:
              find
                  .ancestor(
                    of: find.text('Several parts'),
                    matching: find.byType(Scrollable),
                  )
                  .first,
        );
        expect(t.takeException(), isNull, reason: '$size ×$scale');
        if (scale == 1) {
          expect(date, findsNWidgets(2));
          expect(find.text('Add a date'), findsNothing);
        }
      }
    });

    testWidgets('screens lay out at 320, 768, 1440 and 200% text', (t) async {
      await loadAppFonts();
      await t.runAsync(() async {
        for (final e in _sheet) {
          await saveEvaluative(e);
        }
        await saveConfig(CourseConfig(courseId: 'CS F372', classAverage: 23.8));
      });
      final (key, kernel) = evaluativesFor('CS F372')[1];
      for (final w in <Widget>[
        MarksPage(course: _os),
        AddEvaluativePage(
          courseId: 'CS F372',
          weighted: true,
          unassigned: 0,
          existing: kernel,
          existingKey: key,
        ),
        CourseSetupPage(course: _os),
      ]) {
        for (final size in const [
          Size(320, 640),
          Size(768, 1024),
          Size(1440, 900),
        ]) {
          await pump(t, w, size);
          expect(t.takeException(), isNull, reason: '${w.runtimeType} $size');
        }
        await pump(t, w, const Size(320, 640), 2);
        expect(t.takeException(), isNull, reason: '${w.runtimeType} 200%');
      }
      await pump(t, MarksPage(course: _os), const Size(390, 844));
      expect(find.text('25.36'), findsOneWidget);
      expect(find.text('1.56 ahead of the class'), findsOneWidget);
      expect(
        find.textContaining('DROPPED', findRichText: true),
        findsOneWidget,
      );
      final shots = Platform.environment['SHOTS_DIR'];
      if (shots != null) {
        for (final dark in [false, true]) {
          await pump(
            t,
            Theme(
              data: (dark ? AppPalette.dark : AppPalette.light).materialTheme,
              child: MarksPage(course: _os),
            ),
            const Size(390, 844),
          );
          await t.runAsync(() async {
            final img = await captureImage(
              t.element(find.byType(RepaintBoundary).first),
            );
            final png = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '$shots/marks_${dark ? 'dark' : 'light'}.png',
            ).writeAsBytesSync(png!.buffer.asUint8List());
          });
        }
      }
    });
    testWidgets('Marks shows official averages; the rest are one tap away', (
      t,
    ) async {
      await t.runAsync(() async {
        await saveEvaluative(
          Evaluative(
            courseId: 'CS F372',
            name: 'Quiz 1',
            weight: 10,
            parts: [_p('a', 7, 10)..average = 6, _p('b', 8, 10)..average = 7],
          ),
        );
        await saveConfig(CourseConfig(courseId: 'CS F372', classAverage: 5));
      });
      await pump(t, MarksPage(course: _os), const Size(390, 844));
      // Nothing published: unlabelled, and no typed or derived figure here.
      expect(find.text('no class avg yet'), findsNWidgets(2));
      expect(find.text('Course average'), findsNothing);
      // The comparison still uses the average in play, from the parts.
      expect(find.text('2.00 ahead'), findsOneWidget);

      await t.tap(find.text('Averages'));
      await t.pumpAndSettle();
      // The course average and both part averages were typed.
      expect(find.text('You typed this'), findsNWidgets(3));
      expect(find.text('Worked out from the 2 part averages'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();

      await t.runAsync(() async {
        await t.tap(find.byTooltip('Duplicate Quiz 1'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      expect(find.text('Quiz 2'), findsOneWidget);
      final copy = evaluativesFor('CS F372').last.$2;
      expect(copy.parts.every((p) => p.marks == null), isTrue);

      await pump(t, CourseSetupPage(course: _os), const Size(390, 844));
      expect(find.text('Class average'), findsNothing);
    });

    testWidgets('a retired course says so on its Marks page', (t) async {
      await loadAppFonts();
      retiredCourses.add('CS F372');
      addTearDown(retiredCourses.clear);
      for (final dark in [false, true]) {
        await pump(
          t,
          RepaintBoundary(
            child: Theme(
              data: (dark ? AppPalette.dark : AppPalette.light).materialTheme,
              child: MarksPage(course: _os),
            ),
          ),
          const Size(390, 844),
        );
        expect(find.text('Retired'), findsOneWidget);
        expect(find.textContaining('still counts'), findsOneWidget);
        final shots = Platform.environment['SHOTS_DIR'];
        if (shots == null) continue;
        await t.runAsync(() async {
          final img = await captureImage(
            t.element(find.byType(RepaintBoundary).first),
          );
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File(
            '$shots/retired_marks_${dark ? 'dark' : 'light'}.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    });
  });

  testWidgets('course row shows the delta in words, or nothing', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: Scaffold(
          body: Column(
            children: [
              CourseRow(
                course: _os,
                mode: SemesterMode.actual,
                classDelta: -4.2,
              ),
              CourseRow(course: _os, mode: SemesterMode.actual),
            ],
          ),
        ),
      ),
    );
    expect(find.text('4.20 behind'), findsOneWidget);
    expect(find.textContaining('ahead'), findsNothing);
  });
}

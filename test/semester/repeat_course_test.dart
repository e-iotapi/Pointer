import 'dart:io';
import 'dart:typed_data';

import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/course_ops.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/add_course_sheet.dart';
import 'package:cgpa_calculator/mastercourselist.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Course _c(String id, int g, String sem) => Course(
  title: 'Title $id',
  id: id,
  credits: 3,
  grade1: g,
  grade2: GradeCode.clr,
  discipline: 'A7',
  sem: sem,
  elective: 'CDCN',
);

final _master = [
  Mastercourselist(title: 'Aerospace Propulsion', id: 'AN F341', credits: 3),
];

Evaluative _e(String id) => Evaluative(
  courseId: id,
  name: 'Quiz',
  weight: 10,
  parts: [EvalPart(name: '', outOf: 10)],
);

const _warning =
    'AN F341 Title AN F341 is already in 3 − 2 (grade W). Adding it to '
    '4 − 1 removes that entry, and this one is the one that counts.';

void main() {
  group('sheet', () {
    late Course? added;
    Future<void> open(WidgetTester t, {int grade = GradeCode.w}) async {
      added = null;
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: Scaffold(
            body: Builder(
              builder:
                  (c) => TextButton(
                    onPressed:
                        () async =>
                            added = await Navigator.of(c).push<Course>(
                              MaterialPageRoute(
                                builder:
                                    (_) => Scaffold(
                                      body: AddCourseSheet(
                                        held: [_c('AN F341', grade, '3 - 2')],
                                        sem: '4 - 1',
                                        discipline: 'A7--',
                                        profile: Profile.actual,
                                        master: _master,
                                      ),
                                    ),
                              ),
                            ),
                    child: const Text('open'),
                  ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    Future<void> submit(WidgetTester t) async {
      await t.tap(find.textContaining('Add to 4 − 1', findRichText: true));
      await t.pumpAndSettle();
    }

    testWidgets('a picked course held elsewhere warns; confirm adds', (
      t,
    ) async {
      await open(t);
      await t.enterText(find.byType(TextField), 'aerospace');
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Aerospace Propulsion').last);
      await t.pump();
      await submit(t);
      expect(find.text(_warning), findsOneWidget);
      await t.tap(find.text('Add here'));
      await t.pumpAndSettle();
      expect(added?.id, 'AN F341');
      expect(added?.sem, '4 - 1');
    });

    testWidgets('cancel adds nothing', (t) async {
      await open(t);
      await t.enterText(find.byType(TextField), 'aerospace');
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Aerospace Propulsion').last);
      await t.pump();
      await submit(t);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text(_warning), findsNothing);
      expect(added, isNull);
      expect(find.textContaining('Add to 4 − 1'), findsWidgets);
    });

    testWidgets('with marks stored the warning says they will be cleared; '
        'cancel keeps them', (t) async {
      await t.runAsync(() async {
        registerMarksAdapters();
        await Hive.openBox(marksBoxName, bytes: Uint8List(0));
        await saveEvaluative(_e('AN F341'));
      });
      addTearDown(() => t.runAsync(() => Hive.box(marksBoxName).close()));
      await open(t);
      await t.enterText(find.byType(TextField), 'aerospace');
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Aerospace Propulsion').last);
      await t.pump();
      await submit(t);
      expect(
        find.textContaining('Its marks will be cleared too.'),
        findsOneWidget,
      );
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(added, isNull);
      expect(evaluativesFor('AN F341'), hasLength(1));
    });

    testWidgets('manual entry shows the same warning', (t) async {
      await open(t);
      await t.tap(find.text('Not in the list? Enter it manually'));
      await t.pumpAndSettle();
      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'an');
      await t.enterText(fields.at(1), 'f341');
      await t.enterText(find.widgetWithText(TextField, 'Course name'), 'X');
      await t.pump();
      await submit(t);
      expect(find.text(_warning), findsOneWidget);
    });

    testWidgets('an ungraded other copy names no grade', (t) async {
      await open(t, grade: GradeCode.clr);
      await t.enterText(find.byType(TextField), 'aerospace');
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Aerospace Propulsion').last);
      await t.pump();
      await submit(t);
      expect(
        find.textContaining('is already in 3 − 2. Adding'),
        findsOneWidget,
      );
    });
  });

  group('storage', () {
    late Directory dir;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('repeat');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      await Hive.openBox<Course>('coursesBox');
      registerMarksAdapters();
      await Hive.openBox(marksBoxName);
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      dir.deleteSync(recursive: true);
    });

    test('adds the new entry and deletes the other-semester one', () async {
      final box = Hive.box<Course>('coursesBox');
      await box.put('AN F341', _c('AN F341', GradeCode.w, '3 - 2'));
      await box.put('CS F372', _c('CS F372', 9, '4 - 1'));
      await addCourseReplacingRepeats(_c('AN F341', GradeCode.clr, '4 - 1'));
      final got = [for (final c in box.values) '${c.id}@${c.sem}']..sort();
      expect(got, ['AN F341@4 - 1', 'CS F372@4 - 1']);
    });

    test('a replace clears that course\'s marks, not others\'', () async {
      final box = Hive.box<Course>('coursesBox');
      await box.put('AN F341', _c('AN F341', GradeCode.w, '3 - 2'));
      await saveEvaluative(_e('AN F341'));
      await saveConfig(CourseConfig(courseId: 'AN F341'));
      await saveEvaluative(_e('CS F372'));
      await addCourseReplacingRepeats(_c('AN F341', GradeCode.clr, '4 - 1'));
      expect(evaluativesFor('AN F341'), isEmpty);
      expect(configFor('AN F341'), isNull);
      expect(evaluativesFor('CS F372'), hasLength(1));
    });

    test('an int-keyed old copy is deleted', () async {
      final box = Hive.box<Course>('coursesBox');
      await box.add(_c('AN F341', GradeCode.w, '3 - 2'));
      await saveEvaluative(_e('AN F341'));
      await addCourseReplacingRepeats(_c('AN F341', GradeCode.clr, '4 - 1'));
      expect(
        [for (final c in box.values) '${c.id}@${c.sem}'],
        ['AN F341@4 - 1'],
      );
      expect(evaluativesFor('AN F341'), isEmpty);
    });

    test('a cross-listed repeat is replaced and its marks cleared', () async {
      final box = Hive.box<Course>('coursesBox');
      await box.add(_c('ECON F355', GradeCode.w, '3 - 2'));
      await saveEvaluative(_e('ECON F355'));
      await saveEvaluative(_e('BITS F493'));
      await addCourseReplacingRepeats(_c('BITS F493', GradeCode.clr, '4 - 1'));
      expect(
        [for (final c in box.values) '${c.id}@${c.sem}'],
        ['BITS F493@4 - 1'],
      );
      expect(evaluativesFor('ECON F355'), isEmpty);
      expect(evaluativesFor('BITS F493'), isEmpty);
    });

    test('hasMarksFor ignores unedited seeds', () async {
      await seedDefaultComponents('AN F341', 'Aerospace Propulsion');
      expect(evaluativesFor('AN F341'), isNotEmpty);
      expect(hasMarksFor(['AN F341']), isFalse);
      await saveEvaluative(_e('AN F341'));
      expect(hasMarksFor(['AN F341']), isTrue);
    });

    test('a plain add of a new course leaves marks alone', () async {
      await saveEvaluative(_e('AN F341'));
      await addCourseReplacingRepeats(_c('AN F341', GradeCode.clr, '4 - 1'));
      expect(evaluativesFor('AN F341'), hasLength(1));
    });
  });
}

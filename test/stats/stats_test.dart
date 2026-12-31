import 'dart:io';
import 'dart:ui' as ui;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/forecast.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/grading/requirements.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/stats/stats_controller.dart';
import 'package:cgpa_calculator/features/stats/stats_page.dart';
import 'package:cgpa_calculator/features/stats/widgets/cgpa_chart.dart';
import 'package:cgpa_calculator/features/stats/widgets/degree_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../helpers/fonts.dart';
import '../helpers/transcript.dart';

final _shots = Platform.environment['SHOTS_DIR'];

var _n = 0;
Course _c(String sem, double cr, int g, [String el = 'CDC1']) => Course(
  title: '',
  id: 'C ${_n++}',
  credits: cr,
  grade1: g,
  grade2: GradeCode.clr,
  discipline: 'B3',
  sem: sem,
  elective: el,
);

// Small synthetic record: two graded semesters, one NC, two to come.
final _synthetic = [
  _c('1 - 1', 4, 10),
  _c('1 - 1', 4, 8),
  _c('1 - 2', 3, 9),
  _c('1 - 2', 3, GradeCode.nc, 'Open Elective'),
  _c('2 - 1', 4, GradeCode.clr),
  _c('2 - 2', 4, GradeCode.clr),
];

Future<void> _pump(
  WidgetTester t,
  StatsData d,
  StatsTab v, {
  Size size = const Size(320, 640),
  double textScale = 1,
  AppPalette palette = AppPalette.light,
  VoidCallback? onEditTotal,
  AssignCourse? onAssign,
  void Function(String, bool)? onInclude,
}) async {
  t.view.physicalSize = size * (_shots == null ? 1 : 2);
  t.view.devicePixelRatio = _shots == null ? 1 : 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: palette.materialTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
        home: StatsScreen(
          data: d,
          view: v,
          onViewChanged: (_) {},
          onTargetChanged: (_) {},
          onPlanChanged: (_, _) {},
          onIncludeChanged: onInclude ?? (_, _) {},
          onBack: () {},
          onAssign: onAssign,
          onEditTotal: onEditTotal,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  group('forecast', () {
    test('required average is the exact formula', () {
      const done = GpaTally(
        points: 1195,
        gradedCredits: 155,
        shownCredits: 158,
      );
      final r = requiredAverage(target: 8, done: done, futureCredits: 68)!;
      expect(r.toStringAsFixed(2), '8.66');
      expect(requiredAverage(target: 8, done: done, futureCredits: 0), isNull);
    });

    test('an NC counts as outstanding until it is retaken', () {
      expect(remainingCredits(_synthetic, 'B3--'), 11);
      final retaken = [
        ..._synthetic,
        Course(
          title: '',
          id: _synthetic[3].id,
          credits: 3,
          grade1: 8,
          grade2: GradeCode.clr,
          discipline: 'B3',
          sem: '2 - 1',
          elective: 'Open Elective',
        ),
      ];
      expect(remainingCredits(retaken, 'B3--'), 8);
    });

    test('planned semesters move the CGPA as the tally would', () {
      final d = StatsData.from(
        all: _synthetic,
        discipline: 'B3--',
        target: 9,
        plan: {'2 - 1': 10, '2 - 2': 6},
      );
      // 99 points over 11 credits, then +40/4, then +24/4.
      expect(d.cgpa, 9);
      expect(d.planned.map((p) => p.cgpaAfter), [139 / 15, 163 / 19]);
      expect(d.finish, 163 / 19);
      expect(d.actual.last.cgpa, d.cgpa);
    });

    // UI-13 (owner, 2026-12-31): a retake overwrites the older attempt, whatever
    // it earns, so the forecast drops the old one when the retake counts.
    group('a planned retake replaces the graded attempt', () {
      Course retake({String? id, String sem = '2 - 1'}) => Course(
        title: '',
        id: id ?? _synthetic[0].id,
        credits: _synthetic[0].credits,
        grade1: GradeCode.clr,
        grade2: GradeCode.clr,
        discipline: 'B3',
        sem: sem,
        elective: 'CDC',
      );
      final graded = [for (final c in _synthetic) if (c.grade1 > 0 || c.grade1 == GradeCode.gd) c];
      final old = graded.first;
      final done = cumulativeTally(graded, discipline: 'B3--', profile: Profile.actual);
      StatsData from(Course again, {double sgpa = 4, Set<String> skipped = const {}}) => StatsData.from(
        all: [...graded, again],
        discipline: 'B3--',
        target: 9,
        plan: {again.sem: sgpa},
        skipped: skipped,
      );

      test('even with a lower grade or a zero', () {
        for (final sgpa in [10.0, 4.0, 0.0]) {
          final d = from(retake(id: old.id), sgpa: sgpa);
          final points = done.points - old.grade1 * old.credits + sgpa * old.credits;
          expect(d.finish, closeTo(points / done.gradedCredits, 1e-9), reason: 'sgpa $sgpa');
        }
      });

      test('not while its semester is ticked out', () {
        expect(from(retake(id: old.id), skipped: {'2 - 1'}).finish, closeTo(done.gpa, 1e-9));
      });

      test('the needed average is over the retake alone', () {
        final d = from(retake(id: old.id));
        final rest = done - tally([old], Profile.actual);
        expect(
          d.required,
          closeTo((9 * (rest.gradedCredits + old.credits) - rest.points) / old.credits, 1e-9),
        );
      });

      test('a course that is not a retake adds its credits as before', () {
        final d = from(retake(id: 'NEW F101'), sgpa: 10);
        expect(
          d.finish,
          closeTo((done.points + 10 * old.credits) / (done.gradedCredits + old.credits), 1e-9),
        );
      });
    });

    // Board `Stats`: an unticked semester keeps its SGPA but moves nothing.
    test('a semester ticked out of the forecast is skipped', () {
      final d = StatsData.from(
        all: _synthetic,
        discipline: 'B3--',
        target: 9,
        plan: {'2 - 1': 10, '2 - 2': 6},
        skipped: {'2 - 1'},
      );
      expect(d.planned.map((p) => p.included), [false, true]);
      expect(d.planned.map((p) => p.cgpaAfter), [9, (99 + 24) / 15]);
      expect(d.finish, (99 + 24) / 15);
      expect(d.forecast.map((f) => f.sem), [d.actual.last.sem, '2 - 2']);
    });

    testWidgets('tick boxes report the semester and its new state', (t) async {
      final calls = <(String, bool)>[];
      final d = StatsData.from(
        all: _synthetic,
        discipline: 'B3--',
        target: 9,
        skipped: {'2 - 2'},
      );
      await _pump(
        t,
        d,
        StatsTab.progression,
        size: const Size(390, 1400),
        onInclude: (s, on) => calls.add((s, on)),
      );
      expect(find.text('Tick what to forecast'), findsOneWidget);
      expect(
        find.text('Not in this forecast · tick to include'),
        findsOneWidget,
      );
      Finder box(String sem) => find.byWidgetPredicate(
        (w) => w is Checkbox && w.semanticLabel == 'Forecast $sem',
      );
      await t.tap(box('2 - 1'));
      await t.tap(box('2 - 2'));
      expect(calls, [('2 - 1', false), ('2 - 2', true)]);
    });

    test(
      'real transcript: 8.66 over 68 credits, chart ends on the home CGPA',
      skip: transcriptSkip,
      () {
        final d = StatsData.from(
          all: loadTranscript(),
          discipline: 'B3A7',
          target: 8,
        );
        expect(d.remaining, 68);
        expect(d.required!.toStringAsFixed(2), '8.66');
        expect(d.actual.last.cgpa.toStringAsFixed(2), '7.71');
        expect(d.actual.last.cgpa, d.done.gpa);
        expect(d.audit.totalCredits + d.remaining, 226);
      },
    );

    test('a new user with no CGPA gets a reachable default target (BUG-07)', () {
      expect(StatsData.defaultTarget(0), 7.5);
      // Unchanged for someone who already has a CGPA.
      expect(StatsData.defaultTarget(8.2), 8.5);
    });

    test(
      'finish vs today is the gap between the two rounded figures shown, '
      'not the raw gap (BUG-52)',
      () {
        final d = StatsData.from(
          all: [
            _c('1 - 1', 999, 8), // B
            _c('1 - 1', 1, 9), // A-
            _c('1 - 2', 200, GradeCode.clr), // outstanding
          ],
          discipline: 'B3--',
          target: 9,
          plan: {'1 - 2': 8.0256},
        );
        // Raw: cgpa 8.001 rounds to "8.00", finish 8.0051 rounds to
        // "8.01" — a real 0.01 rise once rounded, though the raw gap
        // (0.0041) is under 0.005 and would round to "0.00" on its own.
        expect(d.cgpa, closeTo(8.001, 1e-9));
        expect(d.finish, closeTo(8.0051, 1e-6));
        expect(d.delta, closeTo(0.01, 1e-9));
      },
    );

    test(
      'the "not with a repeat of X" caveat only follows a reachable '
      'verdict — appending it to "a stretch" contradicted itself (BUG-23)',
      () {
        final courses = [
          _c('1 - 1', 1, 9), // term SGPA 9.00
          _c('1 - 2', 1, 5), // term SGPA 5.00 — the weak one
          _c('2 - 1', 2, GradeCode.clr), // outstanding, so req is defined
        ];
        // avg of the two terms is 7.00; target 6.5 needs 6.00 (reachable,
        // but the weak term alone would not have been enough).
        final reachable = StatsData.from(
          all: courses,
          discipline: 'B3--',
          target: 6.5,
        );
        expect(reachable.required, 6);
        expect(reachable.note, contains('reachable'));
        expect(reachable.note, contains('but not with a repeat of 1 - 2'));

        // Target 7.5 needs 8.00 — a stretch even the best average misses,
        // so singling out the weak term as "the" problem is misleading.
        final stretch = StatsData.from(
          all: courses,
          discipline: 'B3--',
          target: 7.5,
        );
        expect(stretch.required, 8);
        expect(stretch.note, contains('a stretch'));
        expect(stretch.note, isNot(contains('but not with a repeat')));
      },
    );
  });

  group('chart axes (board Stats)', () {
    test('yRange spans the whole numbers the data spans', () {
      expect(yRange([8.76, 7.28, 7.71, 8.10, 8.0]), (7.0, 9.0));
      expect(yRange([8.2, 8.4]), (8.0, 9.0));
      expect(yRange([9.0, 9.0]), (9.0, 10.0));
      expect(yRange([10.0]), (9.0, 10.0));
    });

    test('xLabels picks first, current, last and a landmark', () {
      const sems = [
        '1 - 1',
        '1 - 2',
        '2 - 1',
        '2 - 2',
        'PS 1',
        '3 - 1',
        '3 - 2',
        '4 - 1',
        '4 - 2',
        '5 - 1',
      ];
      expect(xLabels(sems, 7), [0, 7, 9, 4]);
      expect(xLabels(['1 - 1', '1 - 2'], -1), [0, 1]);
    });
  });

  group('StatsScreen', () {
    final d = StatsData.from(all: _synthetic, discipline: 'B3A7', target: 9);

    testWidgets('progression shows the ask and the finish', (t) async {
      await _pump(t, d, StatsTab.progression);
      expect(find.text('TO REACH 9.00'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Plan the rest'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('CGPA', findRichText: true), findsWidgets);
    });

    // Six semesters to plan, so the list is taller than the screen.
    final longPlan = StatsData.from(
      all: [
        ..._synthetic,
        for (final s in ['3 - 1', '3 - 2', '4 - 1', '4 - 2'])
          _c(s, 4, GradeCode.clr),
      ],
      discipline: 'B3A7',
      target: 9,
    );
    double dy(WidgetTester t, Finder f) => t.getTopLeft(f).dy;
    final title = find.text('CGPA by semester');
    final toReach = find.textContaining(RegExp('^TO REACH'));

    Future<void> drag(WidgetTester t, [double by = 500]) async {
      await t.drag(find.byType(ListView), Offset(0, -by));
      await t.pump();
    }

    testWidgets('the chart stays while the plan scrolls', (t) async {
      await _pump(
        t,
        longPlan,
        StatsTab.progression,
        size: const Size(390, 844),
      );
      final chartY = dy(t, title);
      final askY = dy(t, toReach.first);
      await drag(t, 60);
      expect(dy(t, title), chartY);
      expect(title.hitTestable(), findsOneWidget);
      expect(dy(t, toReach.first), lessThan(askY));
    });

    testWidgets('the To reach card scrolls with the plan', (t) async {
      await _pump(
        t,
        longPlan,
        StatsTab.progression,
        size: const Size(390, 844),
      );
      final askY = dy(t, toReach.first);
      final planY = dy(t, find.text('Plan the rest'));
      await drag(t, 60);
      final moved = askY - dy(t, toReach.first);
      expect(moved, greaterThan(0));
      expect(planY - dy(t, find.text('Plan the rest')), moved);
    });

    testWidgets('a short screen does not pin the chart', (t) async {
      await _pump(
        t,
        longPlan,
        StatsTab.progression,
        size: const Size(390, 500),
      );
      await drag(t);
      expect(title.hitTestable(), findsNothing);
    });

    testWidgets('large text does not pin the chart', (t) async {
      await _pump(
        t,
        longPlan,
        StatsTab.progression,
        size: const Size(390, 844),
        textScale: 2,
      );
      await drag(t);
      expect(title.hitTestable(), findsNothing);
    });

    testWidgets('the chart is 170 high pinned or not', (t) async {
      await _pump(
        t,
        longPlan,
        StatsTab.progression,
        size: const Size(390, 844),
      );
      expect(t.getSize(find.byType(CgpaChart)).height, 170);
      await _pump(
        t,
        longPlan,
        StatsTab.progression,
        size: const Size(390, 500),
      );
      expect(t.getSize(find.byType(CgpaChart)).height, 170);
    });

    testWidgets('degree shows requirement cards', (t) async {
      await _pump(t, d, StatsTab.degree);
      expect(find.text('CREDITS EARNED'), findsOneWidget);
      expect(find.text('B3 Core · CDC1', findRichText: true), findsOneWidget);
    });

    test('a total set by hand decides what is left', () {
      final set = StatsData.from(
        all: _synthetic,
        discipline: 'B3A7',
        totalSet: 50,
      );
      expect(set.degreeLeft, 50 - set.audit.totalCredits);
      final low = StatsData.from(
        all: _synthetic,
        discipline: 'B3A7',
        totalSet: 1,
      );
      expect(low.degreeLeft, 0);
    });

    testWidgets('the credits card opens the total, and says it was set', (
      t,
    ) async {
      var taps = 0;
      final set = StatsData.from(
        all: _synthetic,
        discipline: 'B3A7',
        totalSet: 50,
      );
      await _pump(t, set, StatsTab.degree, onEditTotal: () => taps++);
      expect(find.text('of 50'), findsOneWidget);
      expect(find.textContaining('total set by you'), findsOneWidget);
      await t.tap(find.text('CREDITS EARNED'));
      expect(taps, 1);
    });

    group('Ongoing and Unassigned', () {
      Course c(String id, int g, String tag, {double cr = 3}) => Course(
        title: id,
        id: id,
        credits: cr,
        grade1: g,
        grade2: GradeCode.clr,
        discipline: 'A7',
        sem: '3 - 1',
        elective: tag,
      );
      final all = [
        c('CS F211', 9, 'CDC2', cr: 4),
        c('CS F212', GradeCode.ongoing, 'CDC2', cr: 4),
        // Common core: no tag, and not unassigned.
        c('MATH F111', 8, 'CDCN'),
        c('BITS F111', 8, 'CDCN'),
        // Added by hand with no category.
        c('XYZ F101', 7, 'CDCN', cr: 2),
      ];
      final d = StatsData.from(all: all, discipline: '--A7');

      test('Ongoing counts for the degree, never the CGPA', () {
        expect(tally(all, Profile.actual).gradedCredits, 4 + 3 + 3 + 2);
        expect(d.audit.ongoingCredits, 4);
        expect(d.audit.totalCredits, 4 + 4 + 3 + 3 + 2);
        final core = d.audit.categories.firstWhere(
          (a) => a.label == 'A7 Core',
        );
        // Its own core, and the common courses as the first degree's.
        expect(core.credits, 14);
        expect(core.members.map((m) => m.id), [
          'CS F211',
          'CS F212',
          'MATH F111',
          'BITS F111',
        ]);
        // Still to be graded, for the CGPA forecast.
        expect(outstandingCourses(all, '--A7').map((m) => m.id), ['CS F212']);
      });

      test('a course in no requirement lands in Unassigned', () {
        expect(d.audit.unassigned.map((m) => m.id), ['XYZ F101']);
      });

      testWidgets('requirements open to their courses and reassign', (t) async {
        final moved = <(String, String)>[];
        await _pump(
          t,
          d,
          StatsTab.degree,
          size: const Size(390, 844),
          onAssign: (course, tag) async => moved.add((course.id, tag)),
        );
        expect(
          find.textContaining('4 of these credits are ongoing'),
          findsOneWidget,
        );
        final scroll = find.byType(Scrollable).first;
        await t.scrollUntilVisible(
          find.text('A7 Core'),
          200,
          scrollable: scroll,
        );
        await t.tap(find.text('A7 Core'));
        await t.pumpAndSettle();
        expect(
          find.textContaining('CS F212', findRichText: true),
          findsWidgets,
        );
        await t.scrollUntilVisible(
          find.text('Unassigned'),
          200,
          scrollable: scroll,
        );
        await Scrollable.ensureVisible(
          t.element(find.text('Unassigned')),
          alignment: 0.5,
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Unassigned'));
        await t.pumpAndSettle();
        final field = find.bySemanticsLabel(RegExp('^Counts as')).last;
        // Mid-screen, clear of the pinned footer.
        await Scrollable.ensureVisible(t.element(field), alignment: 0.5);
        await t.pumpAndSettle();
        await t.tap(field);
        await t.pumpAndSettle();
        await t.tap(find.text('Open Elective').last);
        await t.pumpAndSettle();
        expect(moved, [('XYZ F101', 'Open Elective')]);
        expect(t.takeException(), isNull);
      });

      test('common courses are not the dual\'s first-degree core (BUG-31)', () {
        final dual = StatsData.from(
          all: [
            for (final m in all)
              Course(
                title: m.title,
                id: m.id,
                credits: m.credits,
                grade1: m.grade1,
                grade2: m.grade2,
                discipline: m.id.startsWith('CS') ? 'A7' : 'B3',
                sem: m.sem,
                elective: m.elective,
              ),
          ],
          discipline: 'B3A7',
        );
        final b3 = dual.audit.categories.firstWhere(
          (a) => a.label == 'B3 Core · CDC1',
        );
        expect(b3.members.map((m) => m.id), isNot(contains('MATH F111')));
        expect(b3.members.map((m) => m.id), isNot(contains('BITS F111')));
        final a7 = d.audit.categories.firstWhere((a) => a.label == 'A7 Core');
        expect(a7.members.map((m) => m.id), containsAll(['MATH F111']));
      });

      test('no bucket when every course has a home', () {
        final clean = StatsData.from(
          all: all.where((m) => m.id != 'XYZ F101').toList(),
          discipline: '--A7',
        );
        expect(clean.audit.unassigned, isEmpty);
      });
    });

    testWidgets('no overflow at 320, 768, 1440 or 200% text', (t) async {
      for (final v in StatsTab.values) {
        for (final size in const [
          Size(320, 640),
          Size(768, 1024),
          Size(1440, 900),
        ]) {
          await _pump(t, d, v, size: size);
          expect(t.takeException(), isNull, reason: '$v $size');
        }
        await _pump(t, d, v, textScale: 2);
        expect(t.takeException(), isNull, reason: '$v 200%');
      }
    });
  });

  group('screenshots', skip: _shots == null || transcriptSkip != null, () {
    for (final palette in [AppPalette.light, AppPalette.dark]) {
      for (final v in StatsTab.values) {
        testWidgets('stats ${palette.name} ${v.name}', (t) async {
          final real = StatsData.from(
            all: loadTranscript(),
            discipline: 'B3A7',
            target: 8,
            skipped: {'5 - 1'},
          );
          await _pump(t, real, v, size: const Size(390, 950), palette: palette);
          await t.runAsync(() async {
            final img = await captureImage(
              t.element(find.byType(RepaintBoundary).first),
            );
            final png = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '$_shots/stats_${palette.name.toLowerCase()}_${v.name}.png',
            ).writeAsBytesSync(png!.buffer.asUint8List());
          });
        });
      }
    }
  });

  group('reassigning on the Degree page', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_assign');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      await Hive.openBox('settingsBox');
      final box = await Hive.openBox<Course>(coursesBoxName);
      Course c(String id, String tag) => Course(
        title: id,
        id: id,
        credits: 3,
        grade1: 8,
        grade2: GradeCode.clr,
        discipline: 'A7',
        sem: '3 - 1',
        elective: tag,
      );
      // Taken as a DEL, but another department's: the rules say OPEL.
      await box.add(c('EEE F311', 'Disciplinary Elective2'));
      await box.add(c('XYZ F101', 'CDCN'));
      pinnedCategories = {};
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
      pinnedCategories = {};
    });

    List<String> idsIn(String label) => [
      for (final a in degreeAudit(allCourses(), '--A7').categories)
        if (a.label == label) ...a.members.map((m) => m.id),
    ];

    test('a category set by hand stays where it was put', () async {
      expect(idsIn('Open Electives'), ['EEE F311']);
      final eee = allCourses().firstWhere((m) => m.id == 'EEE F311');
      await setCourseCategory(eee, Elective.del2.tag);
      expect(idsIn('Disciplinary Electives'), ['EEE F311']);
      expect(idsIn('Open Electives'), isEmpty);
      // Survives a reload of the settings.
      pinnedCategories = {};
      loadPinnedCategories(Hive.box('settingsBox'));
      expect(idsIn('Disciplinary Electives'), ['EEE F311']);
    });

    test("a dual's DEL moved to DEL1 stays there", () async {
      List<String> dual(String label) => [
        for (final a in degreeAudit(allCourses(), 'B3A7').categories)
          if (a.label == label) ...a.members.map((m) => m.id),
      ];
      final eee = allCourses().firstWhere((m) => m.id == 'EEE F311');
      await setCourseCategory(eee, Elective.del1.tag);
      pinnedCategories = {};
      loadPinnedCategories(Hive.box('settingsBox'));
      expect(dual('Disciplinary Elective 1'), ['EEE F311']);
    });

    testWidgets('a dual can move a DEL to DEL1 from the Degree page', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final courses = [
        for (final m in allCourses())
          if (m.id == 'EEE F311') m,
      ];
      pinnedCategories = {'EEE F311'};
      (Course, String)? got;
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: StatsScreen(
            data: StatsData.from(all: courses, discipline: 'B3A7'),
            view: StatsTab.degree,
            onViewChanged: (_) {},
            onTargetChanged: (_) {},
            onPlanChanged: (_, _) {},
            onBack: () {},
            onAssign: (course, tag) async => got = (course, tag),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Disciplinary Elective 2').first);
      await t.pumpAndSettle();
      final field = find.bySemanticsLabel(RegExp('^Counts as')).last;
      await Scrollable.ensureVisible(t.element(field), alignment: 0.5);
      await t.pumpAndSettle();
      await t.tap(field);
      await t.pumpAndSettle();
      expect(find.text('Disciplinary Elective (B3)'), findsOneWidget);
      await t.tap(find.text('Disciplinary Elective (B3)'));
      await t.pumpAndSettle();
      expect(got?.$1.id, 'EEE F311');
      expect(got?.$2, Elective.del1.tag);
    });

    testWidgets('the Unassigned course moves once assigned', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      // Courses in memory: this checks the page rebuilds with the course
      // in its new place; the test above checks what is stored.
      var courses = allCourses().toList();
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: StatefulBuilder(
            builder:
                (context, setState) => StatsScreen(
                  data: StatsData.from(all: courses, discipline: '--A7'),
                  view: StatsTab.degree,
                  onViewChanged: (_) {},
                  onTargetChanged: (_) {},
                  onPlanChanged: (_, _) {},
                  onBack: () {},
                  onAssign: (course, tag) async {
                    pinnedCategories = {...pinnedCategories, course.id};
                    setState(
                      () =>
                          courses = [
                            for (final m in courses)
                              m == course ? m.copyWith(elective: tag) : m,
                          ],
                    );
                  },
                ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final scroll = find.byType(Scrollable).first;
      await t.scrollUntilVisible(
        find.text('Unassigned'),
        200,
        scrollable: scroll,
      );
      await Scrollable.ensureVisible(
        t.element(find.text('Unassigned')),
        alignment: 0.5,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Unassigned'));
      await t.pumpAndSettle();
      final field = find.bySemanticsLabel(RegExp('^Counts as')).last;
      await Scrollable.ensureVisible(t.element(field), alignment: 0.5);
      await t.pumpAndSettle();
      await t.tap(field);
      await t.pumpAndSettle();
      await t.tap(find.text('Open Elective').last);
      await t.pumpAndSettle();
      expect(find.text('Unassigned'), findsNothing);
      await t.tap(find.text('Open Electives'));
      await t.pumpAndSettle();
      expect(find.textContaining('XYZ F101', findRichText: true), findsWidgets);
    });
  });

  group('rebuild perf', () {
    testWidgets('dragging the slider writes the plan once, on release', (t) async {
      final d = StatsData.from(
        all: _synthetic,
        discipline: 'B3--',
        target: 9,
        plan: {'2 - 1': 7, '2 - 2': 7},
      );
      var ticks = 0;
      final writes = <(String, double)>[];
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: StatsScreen(
            data: d,
            view: StatsTab.progression,
            onViewChanged: (_) {},
            onTargetChanged: (_) {},
            onPlanChanged: (_, _) => ticks++,
            onPlanChangeEnd: (sem, v) => writes.add((sem, v)),
            onBack: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      final slider = find.byType(Slider).first;
      await t.ensureVisible(slider);
      await t.pumpAndSettle();
      final w = t.getSize(slider).width;
      final g = await t.startGesture(t.getCenter(slider));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(Offset(w / 30, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(ticks, greaterThan(1));
      expect(writes, hasLength(1));
      expect(writes.single.$1, '2 - 1');
    });

    test('chart repaints on a palette change', () {
      CgpaChartPainter painter({Color grid = Colors.grey}) => CgpaChartPainter(
        actual: const [(sem: '1 - 1', cgpa: 8.0)],
        forecast: const [],
        target: 9,
        line: Colors.black,
        forecastLine: Colors.teal,
        targetLine: Colors.amber,
        grid: grid,
        label: Colors.black54,
        surface: Colors.white,
      );
      final a = painter();
      expect(painter().shouldRepaint(a), isFalse);
      expect(painter(grid: Colors.red).shouldRepaint(a), isTrue);
    });
  });
}

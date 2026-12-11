import 'dart:io';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/semesters.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:cgpa_calculator/features/semester/semester_page.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_menu.dart';
import 'package:cgpa_calculator/features/semester/widgets/semester_pills.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/widgets/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:cgpa_calculator/core/storage/course_order.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../helpers/fonts.dart';

Course _c(
  String title,
  String id,
  double credits,
  int g1, {
  int g2 = GradeCode.clr,
  String sem = '4 - 1',
}) => Course(
  title: title,
  id: id,
  credits: credits,
  grade1: g1,
  grade2: g2,
  discipline: 'B3',
  sem: sem,
  elective: 'CDC',
);

final _courses = [
  _c(
    'Principles of Programming Languages and Compiler Construction With A '
        'Very Long Subtitle',
    'CS F301',
    2,
    7,
  ),
  _c(
    'Business Analysis and Valuation',
    'BITS F493',
    3,
    10,
    g2: 9,
  ).withGrade(3, 9),
  _c('Theory of Computation', 'CS F351', 3, 8),
  _c('Operating Systems', 'CS F372', 4, GradeCode.clr),
  _c('Older course', 'CS F211', 4, 6, sem: '2 - 1'),
];

SemesterData _data(
  SemesterMode mode, {
  String sem = '4 - 1',
  (int, int) compared = (1, 2),
}) => SemesterData.from(
  allCourses: _courses,
  visible: _courses.where((c) => c.sem == sem).toList(),
  sem: sem,
  semesters: semestersFor('B3A7'),
  discipline: 'B3A7',
  mode: mode,
  sort: CourseSort.creditsAsc,
  profileNames: const [
    'Actual',
    'Expected',
    'Profile 3',
    'Profile 4',
    'Profile 5',
  ],
  compared: compared,
);

Future<void> _pump(
  WidgetTester t,
  SemesterData data, {
  Size size = const Size(320, 640),
  double textScale = 1,
  void Function(Course, int)? onTap,
  VoidCallback? onAdd,
  Widget? offshoot,
  void Function(int slot, int profile)? onCompareChanged,
  void Function(Course, int, int)? onCompareGrade,
  ValueChanged<List<Course>>? onReorder,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppPalette.light.materialTheme,
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
      home: Scaffold(
        body: SemesterView(
          data: data,
          greeting: 'Good evening',
          name: 'Siddharth',
          onSemesterSelected: (_) {},
          onSortSelected: (_) {},
          onExport: () {},
          onAddCourse: onAdd ?? () {},
          onCourseTap: onTap ?? (_, _) {},
          onGradePicked: (_, _) {},
          onClearRequested: () {},
          onSwipe: (_) {},
          onOpenAnalytics: () {},
          onOpenCalendar: () {},
          onOpenSettings: () {},
          onToggleTheme: () {},
          offshoot: offshoot,
          onCompareChanged: onCompareChanged,
          onCompareGradePicked: onCompareGrade,
          onReorder: onReorder,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

/// The page's vertical scrollable, not the semester pill strip.
final _page =
    find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;

void main() {
  setUpAll(loadAppFonts);

  group('SemesterData', () {
    test('figures come from core/grading, rounded as the home screen was', () {
      final d = _data(SemesterMode.actual);
      // 4-1: 2×7 + 3×10 + 3×8 = 68 over 8 graded credits; OS ungraded.
      expect(formatGpa(d.current.term), '8.50');
      expect(formatCredits(d.current.term.shownCredits), '8');
      // Overall adds 2-1's 4 credits at 6: 92 / 12.
      expect(formatGpa(d.current.overall), '7.67');
    });

    test('editorial compares the CGPA with last semester\'s', () {
      // 7.67 overall against 6.00 after 2 - 1.
      expect(
        _data(SemesterMode.actual).editorial,
        'Your CGPA is 1.67 above last semester\'s.',
      );
      expect(_data(SemesterMode.actual).editorialEmphasis, '1.67 above');
      // Expected has nothing graded before 4 - 1: no comparison at all.
      expect(
        _data(SemesterMode.expected).editorial,
        'Nothing graded before 4 - 1 to compare with.',
      );
      expect(_data(SemesterMode.expected).editorialEmphasis, isNull);
      // The first graded semester has no last semester either.
      expect(
        _data(SemesterMode.actual, sem: '2 - 1').editorial,
        'Nothing graded before 2 - 1 to compare with.',
      );
      final level = [
        _c('A', 'CS F111', 3, 8, g2: 8, sem: '1 - 1'),
        _c('B', 'CS F222', 3, 8, g2: 8, sem: '1 - 2'),
      ];
      SemesterData on(SemesterMode m) => SemesterData.from(
        allCourses: level,
        visible: [level[1]],
        sem: '1 - 2',
        semesters: semestersFor('B3A7'),
        discipline: 'B3A7',
        mode: m,
        sort: CourseSort.creditsAsc,
        profileNames: const ['Actual', 'Expected', 'P3', 'P4', 'P5'],
      );
      expect(
        on(SemesterMode.expected).editorial,
        'Your expected CGPA is the same as last semester\'s.',
      );
      expect(on(SemesterMode.expected).editorialEmphasis, 'the same as');
      // An earlier semester's tab shows the CGPA as it stood after that
      // semester, and compares that with the one before (tester report).
      final three = [
        _c('A', 'CS F111', 3, 8, sem: '1 - 1'),
        _c('B', 'CS F222', 3, 6, sem: '1 - 2'),
        _c('C', 'CS F333', 3, 10, sem: '2 - 1'),
      ];
      final past = SemesterData.from(
        allCourses: three,
        visible: [three[1]],
        sem: '1 - 2',
        semesters: semestersFor('B3A7'),
        discipline: 'B3A7',
        mode: SemesterMode.actual,
        sort: CourseSort.creditsAsc,
        profileNames: const ['Actual', 'Expected', 'P3', 'P4', 'P5'],
      );
      expect(formatGpa(past.current.overall), '7.00');
      expect(past.editorial, 'Your CGPA is 1.00 below last semester\'s.');
      expect(
        _data(SemesterMode.actual, sem: '4 - 2').editorial,
        'Nothing graded in 4 - 2 yet.',
      );
      expect(
        _data(SemesterMode.compare).editorial,
        'Comparing Actual and Expected grades',
      );
    });

    test('semester list gains the fifth year for dual degrees only', () {
      expect(semestersFor('B3A7'), contains('5 - 2'));
      expect(semestersFor('A7'), isNot(contains('ST 2')));
      expect(semestersFor('A7'), baseSemesters);
      // A single M.Sc. ends at 4 − 2 like a B.E.
      expect(semestersFor('B3--'), baseSemesters);
      expect(isDualDiscipline('B3--'), isFalse);
      expect(isDualDiscipline('--A7'), isFalse);
      expect(isDualDiscipline('B3A7'), isTrue);
    });

    test('credits and GPA formatting', () {
      expect(formatCredits(0.5), '0.5');
      expect(formatCredits(24), '24');
    });
  });

  group('SemesterView', () {
    testWidgets('320px: long title ellipsizes, grade chip stays on screen', (
      t,
    ) async {
      await _pump(t, _data(SemesterMode.actual));
      expect(t.takeException(), isNull);
      final title = find.textContaining('Principles of Programming');
      expect(t.renderObject<RenderParagraph>(title).didExceedMaxLines, isTrue);
      final chip = find.byType(GradeChip).first;
      expect(t.getRect(chip).right, lessThanOrEqualTo(320 - 20 + 0.5));
      expect(find.text('B-'), findsOneWidget);
    });

    testWidgets('stat cards show SGPA and CGPA side by side on a phone', (
      t,
    ) async {
      await _pump(t, _data(SemesterMode.actual));
      expect(find.text('8.50'), findsOneWidget);
      expect(find.text('7.67'), findsOneWidget);
      final cards = find.byType(StatCard);
      expect(t.getRect(cards.at(0)).top, t.getRect(cards.at(1)).top);
    });

    testWidgets('768px: stat cards move into a right rail', (t) async {
      await _pump(t, _data(SemesterMode.actual), size: const Size(768, 1024));
      expect(t.takeException(), isNull);
      final cards = find.byType(StatCard);
      expect(t.getRect(cards.at(0)).left, greaterThan(768 - 280));
      expect(
        t.getRect(cards.at(1)).top,
        greaterThan(t.getRect(cards.at(0)).bottom),
      );
    });

    testWidgets('header offers the switch to the other mode', (t) async {
      await _pump(t, _data(SemesterMode.actual));
      expect(find.byTooltip('Switch to dark mode'), findsOneWidget);
      expect(find.byTooltip('Switch to light mode'), findsNothing);
    });

    testWidgets('ungraded course shows a muted dash, not "CLR"', (t) async {
      await _pump(t, _data(SemesterMode.actual));
      await t.scrollUntilVisible(
        find.text('Operating Systems'),
        200,
        scrollable: _page,
      );
      expect(find.text('CLR'), findsNothing);
      final dash = find.widgetWithText(GradeChip, '–');
      expect(dash, findsOneWidget);
      expect(
        t.getSemantics(dash).getSemanticsData().label,
        contains('No grade'),
      );
    });

    testWidgets('compare shows both grades and no sort/export', (t) async {
      await _pump(t, _data(SemesterMode.compare));
      expect(t.takeException(), isNull);
      expect(find.text('A'), findsOneWidget); // Actual
      expect(find.text('A-'), findsOneWidget); // Expected
      expect(find.bySemanticsLabel('Export gradesheet'), findsNothing);
      expect(find.widgetWithText(PillButton, 'Add'), findsNothing);
    });

    testWidgets('compare shows any two of five profiles and picks them', (
      t,
    ) async {
      final changes = <(int, int)>[];
      final grades = <(String, int, int)>[];
      await _pump(
        t,
        _data(SemesterMode.compare, compared: (3, 1)),
        onCompareChanged: (s, p) => changes.add((s, p)),
        onCompareGrade: (c, p, g) => grades.add((c.id, p, g)),
      );
      expect(find.text('PROFILE 3'), findsOneWidget); // left card
      expect(
        find.text('Comparing Profile 3 and Actual grades'),
        findsOneWidget,
      );
      // Profile 3 has one grade (BITS F493: A-), the rest ungraded.
      expect(find.text('A-'), findsOneWidget);

      await t.tap(find.text('PROFILE 3'));
      await t.pumpAndSettle();
      expect(find.text('Compare with'), findsOneWidget);
      await t.tap(find.text('Profile 5'));
      await t.pumpAndSettle();
      expect(changes, [(0, 5)]);

      // A chip in the left column edits profile 3.
      await t.tap(find.text('A-'));
      await t.pumpAndSettle();
      await t.tap(find.text('B').last);
      await t.pumpAndSettle();
      expect(grades.single.$2, 3);
      expect(grades.single.$1, 'BITS F493');
    });

    testWidgets('offshoot tab shows the supplied panel instead of the list', (
      t,
    ) async {
      await _pump(
        t,
        _data(SemesterMode.offshoot),
        offshoot: const Text('offshoot panel'),
      );
      expect(find.text('offshoot panel'), findsOneWidget);
      expect(find.byType(StatCard), findsNothing);
    });

    testWidgets('tapping a row reports the course and its index', (t) async {
      final taps = <(String, int)>[];
      await _pump(
        t,
        _data(SemesterMode.actual),
        onTap: (c, i) => taps.add((c.id, i)),
      );
      await t.tap(find.text('Theory of Computation'));
      expect(taps, [('CS F351', 2)]);
    });

    // Board `Main`: Add sits beside the sort and export pills; the card at
    // the foot of the list only shows while the semester is empty.
    testWidgets('the Add pill fires', (t) async {
      var adds = 0;
      await _pump(t, _data(SemesterMode.actual), onAdd: () => adds++);
      await t.tap(find.widgetWithText(PillButton, 'Add'));
      expect(adds, 1);
      expect(find.text('Add a course'), findsNothing);
    });

    testWidgets('no overflow at 320, 768, 1440 or 200% text', (t) async {
      for (final mode in [SemesterMode.actual, SemesterMode.compare]) {
        for (final size in const [
          Size(320, 640),
          Size(768, 1024),
          Size(1440, 900),
        ]) {
          await _pump(t, _data(mode), size: size);
          expect(t.takeException(), isNull, reason: '$mode $size');
        }
        await _pump(t, _data(mode), textScale: 2);
        expect(t.takeException(), isNull, reason: '$mode 200%');
      }
    });
  });

  group('SemesterPills', () {
    Future<void> pump(WidgetTester t, List<String> sems) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: Scaffold(
            body: SemesterPills(
              semesters: sems,
              selected: sems.first,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    bool enabled(WidgetTester t, IconData icon) =>
        t
            .widget<InkWell>(
              find.ancestor(
                of: find.byIcon(icon),
                matching: find.byType(InkWell),
              ),
            )
            .onTap !=
        null;

    testWidgets('arrows page an overflowing strip, dimmed at each end', (
      t,
    ) async {
      await pump(t, [
        for (var y = 1; y <= 5; y++)
          for (final h in [1, 2]) '$y - $h',
      ]);
      const left = Icons.chevron_left_rounded,
          right = Icons.chevron_right_rounded;
      expect(enabled(t, left), isFalse);
      expect(enabled(t, right), isTrue);
      final list = find.byType(Scrollable);
      double offset() => t.state<ScrollableState>(list).position.pixels;
      await t.tap(find.byIcon(right));
      await t.pumpAndSettle();
      expect(offset(), greaterThan(0));
      expect(enabled(t, left), isTrue);
      for (var i = 0; i < 10 && enabled(t, right); i++) {
        await t.tap(find.byIcon(right));
        await t.pumpAndSettle();
      }
      expect(enabled(t, right), isFalse);
      await t.tap(find.byIcon(left));
      await t.pumpAndSettle();
      expect(enabled(t, right), isTrue);
    });

    testWidgets('no arrows when every semester fits', (t) async {
      await pump(t, ['1 - 1', '1 - 2']);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
    });
  });

  group('saveCourse', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_test');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      await Hive.openBox<Course>(coursesBoxName);
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
    });

    test('writes back under an int key instead of duplicating', () async {
      final box = Hive.box<Course>(coursesBoxName);
      await box.add(_courses[2]); // int key, as addCourse does
      await box.put(_courses[1].id, _courses[1]); // id key, as seeding does
      await saveCourse(_courses[2].withGrade(1, 10));
      await saveCourse(_courses[1].withGrade(2, 4));
      expect(box.length, 2);
      expect(box.values.firstWhere((c) => c.id == 'CS F351').grade1, 10);
      expect(box.values.firstWhere((c) => c.id == 'BITS F493').grade2, 4);
      expect(box.values.firstWhere((c) => c.id == 'BITS F493').grade1, 10);
    });

    test('profiles 3 to 5 survive copies and saving', () async {
      final c = _courses[2].withGrade(4, 7);
      expect(c.gradeFor(4), 7);
      expect(c.gradeFor(3), GradeCode.clr);
      expect(c.copyWith(sem: '4 - 2').more, {4: 7});
      expect(c.withGrade(1, 8).gradeFor(4), 7);
      await saveCourse(c);
      expect(Hive.box<Course>(coursesBoxName).get(c.id)!.gradeFor(4), 7);
      await copyProfile(4, 5);
      expect(Hive.box<Course>(coursesBoxName).get(c.id)!.gradeFor(5), 7);
      expect(profileIsEmpty(3), isTrue);
      expect(profileIsEmpty(5), isFalse);
    });

    test('a course not yet stored is keyed by its id', () async {
      await saveCourse(_courses[0]);
      expect(Hive.box<Course>(coursesBoxName).get('CS F301'), isNotNull);
    });
  });

  group('manual order', () {
    test('a saved order applies; courses not in it go after, in place', () {
      final visible = _courses.where((c) => c.sem == '4 - 1').toList();
      final ordered = orderCourses(visible, ['CS F372', 'CS F301']);
      expect(ordered.map((c) => c.id), [
        'CS F372',
        'CS F301',
        'BITS F493',
        'CS F351',
      ]);
      expect(CourseSort.fromKey('Custom'), CourseSort.custom);
    });

    testWidgets('rows drag by a handle, and move for screen readers', (
      t,
    ) async {
      List<Course>? order;
      for (final (size, scale) in const [
        (Size(320, 640), 1.0),
        (Size(320, 640), 2.0),
        (Size(768, 1024), 1.0),
      ]) {
        await _pump(
          t,
          _data(SemesterMode.actual),
          size: size,
          textScale: scale,
          onReorder: (o) => order = o,
        );
        expect(t.takeException(), isNull, reason: '$size $scale');
      }
      await _pump(
        t,
        _data(SemesterMode.actual),
        size: const Size(390, 844),
        onReorder: (o) => order = o,
      );
      expect(find.byTooltip('Drag to reorder'), findsNWidgets(4));

      final handle = t.ensureSemantics();
      final row = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.customSemanticsActions?.keys.any(
                  (a) => a.label == 'Move down',
                ) ??
                false),
      );
      final first = t.widget<Semantics>(row.first);
      first.properties.customSemanticsActions!.entries
          .firstWhere((e) => e.key.label == 'Move down')
          .value();
      expect(order!.first.id, _data(SemesterMode.actual).courses[1].id);
      expect(order![1].id, _data(SemesterMode.actual).courses[0].id);
      handle.dispose();

      // A real drag: the first row's handle to below the second row.
      order = null;
      final grip = find.byTooltip('Drag to reorder').first;
      final gesture = await t.startGesture(t.getCenter(grip));
      for (var i = 0; i < 12; i++) {
        await gesture.moveBy(const Offset(0, 15));
        await t.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await t.pumpAndSettle();
      expect(order, isNotNull);
      expect(order!.first.id, isNot(_data(SemesterMode.actual).courses[0].id));

      // A long-press first (a finger resting on the grip): no tooltip, and
      // the drag afterwards still reorders (BUG-46).
      order = null;
      final held = await t.startGesture(t.getCenter(grip));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Drag to reorder'), findsNothing);
      for (var i = 0; i < 12; i++) {
        await held.moveBy(const Offset(0, 15));
        await t.pump(const Duration(milliseconds: 16));
      }
      await held.up();
      await t.pumpAndSettle();
      expect(order, isNotNull);
    });
  });

  testWidgets('tapping the selected grade in the menu clears it', (t) async {
    int? got = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (c) => TextButton(
                onPressed: () async {
                  got = await showGradeMenu(c, current: 10, title: 'X');
                },
                child: const Text('open'),
              ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('A'));
    await t.pumpAndSettle();
    expect(got, GradeCode.clr);
  });

  group('rebuild perf', () {
    Finder page(SemesterMode m) => find.byWidgetPredicate(
      (w) => w is KeyedSubtree && w.key == ValueKey(m),
    );

    testWidgets('rows are keyed by Hive key, not code', (t) async {
      late Directory dir;
      final ps = [
        _c('Practice School II', 'BITS F412', 10, 9),
        _c('Practice School II (second)', 'BITS F412', 12, 8),
      ];
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('hive_rows');
        Hive.init(dir.path);
        if (!Hive.isAdapterRegistered(0)) {
          Hive.registerAdapter(CourseAdapter());
        }
        final box = await Hive.openBox<Course>(coursesBoxName);
        await box.put('BITS F412', ps[0]);
        await box.put('BITS F412#2', ps[1]);
      });
      addTearDown(
        () => t.runAsync(() async {
          await Hive.deleteFromDisk();
          await dir.delete(recursive: true);
        }),
      );
      final data = SemesterData.from(
        allCourses: ps,
        visible: ps,
        sem: '4 - 1',
        semesters: semestersFor('B3A7'),
        discipline: 'B3A7',
        mode: SemesterMode.actual,
        sort: CourseSort.creditsAsc,
        profileNames: const ['Actual', 'Expected', 'P3', 'P4', 'P5'],
        compared: (1, 2),
      );
      List<Course>? order;
      await _pump(
        t,
        data,
        size: const Size(390, 844),
        onReorder: (o) => order = o,
      );
      expect(
        [for (final c in ps) (rowKey(c) as ValueKey).value],
        ['BITS F412', 'BITS F412#2'],
      );
      expect(find.byKey(rowKey(ps[0])), findsOneWidget);
      expect(find.byKey(rowKey(ps[1])), findsOneWidget);
      expect(find.text('Practice School II'), findsOneWidget);
      expect(find.text('Practice School II (second)'), findsOneWidget);

      final handle = t.ensureSemantics();
      final row = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.customSemanticsActions?.keys.any(
                  (a) => a.label == 'Move down',
                ) ??
                false),
      );
      t
          .widget<Semantics>(row.first)
          .properties
          .customSemanticsActions!
          .entries
          .firstWhere((e) => e.key.label == 'Move down')
          .value();
      expect([for (final c in order!) c.key], ['BITS F412#2', 'BITS F412']);
      handle.dispose();
    });

    /// Pumps Semester on Actual; the returned notifier switches profile.
    Future<ValueNotifier<SemesterMode>> switchable(
      WidgetTester t, {
      bool still = false,
    }) async {
      final mode = ValueNotifier(SemesterMode.actual);
      addTearDown(mode.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: still),
                child: child!,
              ),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: mode,
              builder:
                  (_, m, _) => SemesterView(
                    data: _data(m),
                    greeting: 'Good evening',
                    name: 'Siddharth',
                    onSemesterSelected: (_) {},
                    onSortSelected: (_) {},
                    onExport: () {},
                    onAddCourse: () {},
                    onCourseTap: (_, _) {},
                    onGradePicked: (_, _) {},
                    onClearRequested: () {},
                    onSwipe: (_) {},
                    onOpenAnalytics: () {},
                    onOpenCalendar: () {},
                    onOpenSettings: () {},
                    onToggleTheme: () {},
                  ),
            ),
          ),
        ),
      );
      return mode;
    }

    testWidgets('profile switch pages are repaint boundaries', (t) async {
      final mode = await switchable(t);
      mode.value = SemesterMode.expected;
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      for (final m in [SemesterMode.actual, SemesterMode.expected]) {
        expect(page(m), findsOneWidget, reason: '$m');
        expect(t.widget<KeyedSubtree>(page(m)).child, isA<RepaintBoundary>());
      }
      IgnorePointer gate(SemesterMode m) => t.widget<IgnorePointer>(
        find.ancestor(of: page(m), matching: find.byType(IgnorePointer)).first,
      );
      expect(gate(SemesterMode.actual).ignoring, isTrue);
      expect(gate(SemesterMode.expected).ignoring, isFalse);
      await t.pumpAndSettle();
      expect(page(SemesterMode.actual), findsNothing);
    });

    testWidgets('reduced motion switches profile instantly', (t) async {
      final mode = await switchable(t, still: true);
      mode.value = SemesterMode.expected;
      await t.pump();
      expect(page(SemesterMode.actual), findsNothing);
      expect(page(SemesterMode.expected), findsOneWidget);
    });
  });
}

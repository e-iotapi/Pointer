import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/add_course_controller.dart';
import 'package:cgpa_calculator/features/semester/add_course_sheet.dart';
import 'package:cgpa_calculator/features/semester/semester_controller.dart';
import 'package:cgpa_calculator/features/semester/widgets/course_row.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_menu.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_scrubber.dart';
import 'package:cgpa_calculator/mastercourselist.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _long = '${'A' * 30} ${'B' * 29}'; // 60 characters

final _master = [
  Mastercourselist(
    title: 'Principles of Aerodynamics',
    id: 'AN F311',
    credits: 3,
  ),
  Mastercourselist(title: 'Aerodynamics Lab', id: 'AN F312', credits: 1),
  Mastercourselist(title: 'Aerospace Propulsion', id: 'AN F341', credits: 3),
  Mastercourselist(title: _long, id: 'LONG F101', credits: 4),
];

Course _c(String id, int g, String sem, [String? title]) => Course(
  title: title ?? id,
  id: id,
  credits: 3,
  grade1: g,
  grade2: GradeCode.clr,
  discipline: 'A7',
  sem: sem,
  elective: 'CDCN',
);

final _held = [_c('AN F341', 9, '3 - 2'), _c('CS F372', 9, '4 - 1')];

Widget _app(Widget w) =>
    MaterialApp(theme: AppPalette.light.materialTheme, home: Scaffold(body: w));

void main() {
  test('search matches code or name and flags courses already held', () {
    final hits = searchCourses(
      'aero',
      held: _held,
      discipline: 'A7--',
      master: _master,
    );
    expect(hits.map((h) => h.id), ['AN F311', 'AN F312', 'AN F341']);
    expect(hits.last.heldIn, '3 - 2');
    expect(hits.first.heldIn, isNull);
    expect(
      searchCourses(
        'anf31',
        held: _held,
        discipline: 'A7--',
        master: _master,
      ).length,
      2,
    );
    expect(
      searchCourses('  ', held: _held, discipline: 'A7--', master: _master),
      isEmpty,
    );
  });

  test('category defaults follow the legacy rules', () {
    expect(categoryFor('HSS F222', 'A7--'), Elective.humanity.tag);
    expect(categoryFor('ZZZ F999', 'A7--'), Elective.open.tag);
    // The degree's own department, even off the DEL list (projects).
    expect(categoryFor('CS F266', 'A7--'), Elective.del1.tag);
    expect(categoryFor('CS F376', 'B3A7'), Elective.del2.tag);
    expect(categoryFor('ME F376', 'A7--'), Elective.open.tag);
    expect(categoryOptions('A7--'), isNot(contains(Elective.cdc2.tag)));
    // DEL1 is the first half's, DEL2 the second's; a dual has both.
    expect(categoryOptions('B3A7'), [
      noCategory,
      Elective.cdc1.tag,
      Elective.cdc2.tag,
      Elective.open.tag,
      Elective.humanity.tag,
      Elective.del1.tag,
      Elective.del2.tag,
    ]);
    expect(categoryOptions('B3--'), [
      noCategory,
      Elective.cdc1.tag,
      Elective.open.tag,
      Elective.humanity.tag,
      Elective.del1.tag,
    ]);
    expect(categoryOptions('--A7'), [
      noCategory,
      Elective.cdc2.tag,
      Elective.open.tag,
      Elective.humanity.tag,
      Elective.del2.tag,
    ]);
    expect(categoryOptions('A7--'), [
      noCategory,
      Elective.cdc1.tag,
      Elective.open.tag,
      Elective.humanity.tag,
      Elective.del1.tag,
    ]);
    expect(
      categoryLabel(Elective.del1.tag, 'B3A7'),
      'Disciplinary Elective (B3)',
    );
    expect(categoryLabel(Elective.cdc1.tag, 'A7--'), 'CDC (A7)');
  });

  test('SGPA change is before and after, via the one tally', () {
    final hit =
        searchCourses(
          'AN F311',
          held: _held,
          discipline: 'A7--',
          master: _master,
        ).first;
    final c = newCourse(
      hit,
      sem: '4 - 1',
      discipline: 'A7--',
      category: hit.category,
      profile: Profile.actual,
      grade: 10,
    );
    expect(c.discipline, 'A7');
    final (before, after) = sgpaChange(
      _held,
      c,
      sem: '4 - 1',
      discipline: 'A7--',
      profile: Profile.actual,
    );
    expect(before, 9.0);
    expect(after, 9.5);
  });

  testWidgets('grade chip opens the menu and never the row', (t) async {
    var rowTaps = 0;
    int? picked;
    await t.pumpWidget(
      _app(
        ListView(
          children: [
            CourseRow(
              course: _held.last,
              mode: SemesterMode.actual,
              onTap: () => rowTaps++,
              onGradePicked: (g) => picked = g,
            ),
          ],
        ),
      ),
    );
    final chip = find.byType(GradeScrubber);
    expect(t.getSize(chip).height, greaterThanOrEqualTo(44));
    expect(t.getSize(chip).width, greaterThanOrEqualTo(44));
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(rowTaps, 0);
    expect(find.text('Not yet'), findsOneWidget);
    expect(find.byTooltip('Not graded yet'), findsOneWidget);
    expect(find.text(specialGradesNote), findsOneWidget);
    // A popover under the chip, right-aligned to it; the row stays visible.
    final menu = t.getRect(find.byType(GradeMenu));
    final chipRect = t.getRect(chip);
    expect(menu.width, 216);
    // Below the chip, or above it when there is no room; never over it.
    expect(menu.top > chipRect.bottom || menu.bottom < chipRect.top, isTrue);
    // Right-aligned to the chip, held inside the 20px gutter.
    expect(menu.right, closeTo(chipRect.right.clamp(0, 800 - 20), 1));
    await t.tap(find.text('GD'));
    await t.pumpAndSettle();
    expect(picked, GradeCode.gd);
    expect(rowTaps, 0);
    await t.tap(find.text('CS F372').first);
    expect(rowTaps, 1);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('60-character title ellipsizes at 320px, text ×$scale', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          builder:
              (c, child) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: Scaffold(
            // The row, then the sheet at its real height: 88% of 640 less
            // the drag handle.
            body: ListView(
              children: [
                CourseRow(
                  course: _c('LONG F101', 10, '4 - 1', _long),
                  mode: SemesterMode.actual,
                ),
                SizedBox(
                  height: 515,
                  child: AddCourseSheet(
                    held: _held,
                    sem: '4 - 1',
                    discipline: 'A7--',
                    profile: Profile.actual,
                    master: _master,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.enterText(find.byType(TextField), 'long');
      // Hits follow a pause in typing (docs/topics/05_ui_and_routing.md).
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text(_long).last);
      await t.pump();
      expect(t.takeException(), isNull);
      final texts = t.widgetList<Text>(find.text(_long)).toList();
      expect(texts.length, 3); // row, result, selected card
      expect(texts.every((x) => x.overflow == TextOverflow.ellipsis), isTrue);
      expect(
        find.textContaining('Add to 4 − 1', findRichText: true),
        findsOneWidget,
      );
    });
  }

  testWidgets('the selected card fits: wrapped grades, a 38px field', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: Scaffold(
          body: SizedBox(
            height: 515,
            child: AddCourseSheet(
              held: _held,
              sem: '4 - 1',
              discipline: 'A7--',
              profile: Profile.actual,
              master: _master,
            ),
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), 'long');
    // Hits follow a pause in typing (docs/topics/05_ui_and_routing.md).
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.text(_long).last);
    await t.pump();
    // The title wraps to two lines before it gives up.
    expect(t.widget<Text>(find.text(_long).last).maxLines, 2);
    // All fourteen grades wrap into at most four 36px rows, not a column of
    // full-width bars, and the whole card stays short.
    final first = t.getTopLeft(find.text('A').last).dy;
    final last = t.getTopLeft(find.text('Not yet')).dy;
    expect(last - first, lessThanOrEqualTo(3 * 36));
    final top = t.getTopLeft(find.text('SELECTED')).dy;
    expect(t.getBottomLeft(find.text('Not yet')).dy - top, lessThan(260));

    final field = find.bySemanticsLabel(RegExp('^Counts as'));
    expect(t.getSize(field).height, 38);
    await t.tap(field);
    await t.pumpAndSettle();
    expect(find.text('COUNTS AS'), findsNWidgets(2));
    await t.tap(find.byType(CardRow).last);
    await t.pumpAndSettle();
    expect(find.text('COUNTS AS'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('manual entry at 320px, text ×$scale', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Course? added;
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          builder:
              (c, child) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: Scaffold(
            body: Builder(
              builder:
                  (c) => Center(
                    child: TextButton(
                      onPressed:
                          () async =>
                              added = await showAddCourseSheet(
                                c,
                                held: _held,
                                sem: '4 - 1',
                                discipline: 'A7--',
                                profile: Profile.actual,
                              ),
                      child: const Text('open'),
                    ),
                  ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.text('Not in the list? Enter it manually'));
      await t.pumpAndSettle();
      expect(find.text('Enter it manually'), findsOneWidget);
      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'cs');
      await t.enterText(fields.at(1), 'f372');
      await t.pump();
      expect(find.textContaining('already in 4 − 1'), findsOneWidget);
      await t.enterText(fields.at(1), 'f499');
      final list =
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first;
      final titleField = find.widgetWithText(TextField, 'Course name');
      await t.scrollUntilVisible(titleField, 100, scrollable: list);
      await t.enterText(titleField, _long);
      await t.pump();
      expect(t.takeException(), isNull);
      final title = t.widget<TextField>(find.byType(TextField).last);
      expect(title.maxLines, 2); // wraps, never cut
      await t.scrollUntilVisible(
        find.byTooltip('Fewer credits'),
        100,
        scrollable: list,
      );
      await t.tap(find.byTooltip('Fewer credits'));
      await t.pump();
      await t.scrollUntilVisible(find.text('GD'), 100, scrollable: list);
      await t.tap(find.text('A'));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.textContaining('Degree progress'), findsOneWidget);
      await t.tap(find.textContaining('Add to 4 − 1', findRichText: true));
      await t.pumpAndSettle();
      expect(added?.id, 'CS F499');
      expect(added?.title, _long);
      expect(added?.credits, 2);
      expect(added?.grade1, 10);
      // A7's own department: its DEL, even off the DEL list.
      expect(added?.elective, Elective.del1.tag);
    });
  }

  testWidgets('manual needs code, title and credits; Close adds nothing', (
    t,
  ) async {
    var closed = false;
    Course? added;
    await t.pumpWidget(
      _app(
        Builder(
          builder:
              (c) => TextButton(
                onPressed: () async {
                  added = await showAddCourseSheet(
                    c,
                    held: _held,
                    sem: '4 - 1',
                    discipline: 'A7--',
                    profile: Profile.actual,
                  );
                  closed = true;
                },
                child: const Text('open'),
              ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Not in the list? Enter it manually'));
    await t.pumpAndSettle();
    bool enabled() =>
        t
            .widget<InkWell>(
              find
                  .ancestor(
                    of: find.textContaining('Add to 4 − 1', findRichText: true),
                    matching: find.byType(InkWell),
                  )
                  .first,
            )
            .onTap !=
        null;
    expect(enabled(), isFalse);
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'cs');
    await t.enterText(fields.at(1), 'f499');
    await t.pump();
    expect(enabled(), isFalse, reason: 'no title yet');
    await t.enterText(find.widgetWithText(TextField, 'Course name'), 'Extra');
    await t.pump();
    expect(enabled(), isTrue);
    await t.tap(find.byTooltip('Back to search'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(closed, isTrue);
    expect(added, isNull);
  });

  testWidgets('past 25 credits asks for an override', (t) async {
    // 24 credits already in 4 - 1.
    final full = [for (var i = 0; i < 8; i++) _c('CS F30$i', 9, '4 - 1')];
    expect(semesterCredits(full, '4 - 1'), 24);
    Course? added;
    await t.pumpWidget(
      _app(
        Builder(
          builder:
              (c) => TextButton(
                onPressed:
                    () async =>
                        added = await showAddCourseSheet(
                          c,
                          held: full,
                          sem: '4 - 1',
                          discipline: 'A7--',
                          profile: Profile.actual,
                        ),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Not in the list? Enter it manually'));
    await t.pumpAndSettle();
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'cs');
    await t.enterText(fields.at(1), 'f499');
    await t.enterText(find.widgetWithText(TextField, 'Course name'), 'Extra');
    await t.pump();
    final add = find.textContaining('Add to 4 − 1', findRichText: true);

    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.text('Over 25 credits'), findsOneWidget);
    expect(find.textContaining('to 27 credits'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(added, isNull);
    expect(add, findsOneWidget, reason: 'the sheet stays open');

    await t.tap(add);
    await t.pumpAndSettle();
    await t.tap(find.text('I have approval, add it'));
    await t.pumpAndSettle();
    expect(added?.id, 'CS F499');
  });

  testWidgets('the U group has no 25-credit cap', (t) async {
    final was = AppSettings.instance.batch;
    AppSettings.instance.batch = firstUBatch;
    addTearDown(() => AppSettings.instance.batch = was);
    // 24 credits already in 4 - 1.
    final full = [for (var i = 0; i < 8; i++) _c('CS F30$i', 9, '4 - 1')];
    expect(semesterCredits(full, '4 - 1'), 24);
    Course? added;
    await t.pumpWidget(
      _app(
        Builder(
          builder:
              (c) => TextButton(
                onPressed:
                    () async =>
                        added = await showAddCourseSheet(
                          c,
                          held: full,
                          sem: '4 - 1',
                          discipline: 'A7--',
                          profile: Profile.actual,
                        ),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Not in the list? Enter it manually'));
    await t.pumpAndSettle();
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'cs');
    await t.enterText(fields.at(1), 'f499');
    await t.enterText(find.widgetWithText(TextField, 'Course name'), 'Extra');
    await t.pump();
    final add = find.textContaining('Add to 4 − 1', findRichText: true);

    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.text('Over 25 credits'), findsNothing);
    expect(added?.id, 'CS F499');
  });

  testWidgets('grade menu fits at 320px with 200% text', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        builder:
            (c, child) => MediaQuery(
              data: MediaQuery.of(
                c,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
        home: Scaffold(
          body: ListView(
            children: [
              CourseRow(
                course: _held.last,
                mode: SemesterMode.actual,
                onGradePicked: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.byType(GradeScrubber));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final menu = t.getRect(find.byType(GradeMenu));
    expect(menu.left, greaterThanOrEqualTo(16));
    expect(menu.right, lessThanOrEqualTo(304));
    expect(menu.bottom, lessThanOrEqualTo(640));
  });
}

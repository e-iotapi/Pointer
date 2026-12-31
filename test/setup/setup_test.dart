import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'dart:io';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/auth_util.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/import/erp_import_page.dart';
import 'package:cgpa_calculator/features/setup/degree_setup_page.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Future<void> _pump(
  WidgetTester t,
  Widget child, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppPalette.light.materialTheme,
      builder:
          (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
              textScaler: TextScaler.linear(scale),
              // The install card's nudge never settles.
              disableAnimations: true,
            ),
            child: child!,
          ),
      home: KeyedSubtree(key: UniqueKey(), child: child),
    ),
  );
  await t.pumpAndSettle();
}

Course _graded(String id, String discipline, int grade) => Course(
  title: id,
  id: id,
  credits: 4,
  grade1: grade,
  grade2: -2,
  discipline: discipline,
  sem: '1 - 1',
  elective: 'CDC',
);

void main() {
  group('parseBitsAddress', () {
    test('reads level, batch and campus', () {
      final a = parseBitsAddress('f20230123@goa.bits-pilani.ac.in');
      expect(a, (level: DegreeLevel.first, year: 2023, campus: Campus.goa));
      expect(parseBitsAddress('H20240456@Hyderabad.bits-pilani.ac.in'), (
        level: DegreeLevel.higher,
        year: 2024,
        campus: Campus.hyderabad,
      ));
      expect(
        parseBitsAddress('p20210001@pilani.bits-pilani.ac.in').level,
        DegreeLevel.phd,
      );
    });

    test('an unknown subdomain or year is left to ask, never guessed', () {
      final a = parseBitsAddress('f20230123@newcampus.bits-pilani.ac.in');
      expect(a.campus, isNull);
      expect(a.year, 2023);
      expect(parseBitsAddress('f19870123@goa.bits-pilani.ac.in').year, isNull);
      expect(parseBitsAddress('someone@gmail.com'), (
        level: null,
        year: null,
        campus: null,
      ));
      expect(parseBitsAddress(null).campus, isNull);
    });
  });

  test('programmes are filtered by campus', () {
    final goa = programmesAt(Campus.goa).map((p) => p.code);
    final hyd = programmesAt(Campus.hyderabad).map((p) => p.code);
    expect(goa, containsAll(['AC', 'A7', 'B3']));
    expect(goa, isNot(contains('A2')));
    expect(goa, isNot(contains('A5')));
    expect(hyd, containsAll(['A2', 'A5']));
    expect(hyd, isNot(contains('AC')));
    expect(programmeFor('AJ')?.gap, isNotNull);
  });

  group('DegreeSetupPage', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hive_setup');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
      await Hive.openBox('settingsBox');
      await Hive.openBox<Course>('coursesBox');
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
      AppSettings.instance.campus = null;
    });

    testWidgets('prefills from the address; every code has its name', (
      t,
    ) async {
      var done = 0;
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () => done++,
        ),
      );
      expect(find.text('Goa'), findsOneWidget);
      expect(find.text('2023 batch'), findsOneWidget);
      expect(find.text('Choose a programme'), findsOneWidget);

      await t.tap(find.text('Dual degree'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^DUAL DEGREE')));
      await t.pumpAndSettle();
      // The pick page: Goa's M.Sc. programmes, by name.
      expect(find.text('DUAL DEGREE · GOA'), findsOneWidget);
      expect(find.text('B.E. Computer Science'), findsNothing);
      await t.tap(find.text('M.Sc. Economics'));
      await t.pumpAndSettle();

      await t.tap(find.bySemanticsLabel(RegExp('^DISCIPLINE')));
      await t.pumpAndSettle();
      expect(find.text('B.Pharm.'), findsNothing);
      await t.enterText(find.byType(TextField), 'computer sc');
      await t.pump();
      await t.tap(find.text('B.E. Computer Science'));
      await t.pumpAndSettle();

      // Back on setup: codes sit beside their names.
      expect(find.text('B3'), findsOneWidget);
      expect(find.text('M.Sc. Economics'), findsOneWidget);
      expect(find.text('A7'), findsOneWidget);
      expect(find.text('B.E. Computer Science'), findsOneWidget);
      expect(find.textContaining('core courses across'), findsOneWidget);
      expect(find.text('Set up B3 A7'), findsOneWidget);

      await t.ensureVisible(find.text('Set up B3 A7'));
      // Seeding writes to Hive, which needs real time.
      await t.runAsync(() async {
        await t.tap(find.text('Set up B3 A7'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await t.pumpAndSettle();
      expect(AppSettings.instance.discipline, 'B3A7');
      expect(AppSettings.instance.batch, 23);
      expect(Hive.box('settingsBox').get('campus'), 'goa');
      expect(Hive.box<Course>('coursesBox').isNotEmpty, isTrue);

      // Step 2: the import, skippable.
      expect(find.byType(ErpImportPage), findsOneWidget);
      expect(find.text('SETUP · 2 OF 2'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Skip — I will enter grades myself'),
        200,
      );
      await t.tap(find.text('Skip — I will enter grades myself'));
      await t.pumpAndSettle();
      expect(done, 1);
    });

    testWidgets('after a settings reset, the courses and grades stay', (
      t,
    ) async {
      final box = Hive.box<Course>('coursesBox');
      await t.runAsync(() async {
        await box.put('CS F111', _graded('CS F111', 'A7', 9));
        await box.put('MY F101', _graded('MY F101', 'A7', 10));
        await AppSettings.resetSaved();
      });
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      // Another degree than theirs, the worst pick: still nothing is lost.
      await t.tap(find.bySemanticsLabel(RegExp('^YOUR PROGRAMME')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'mechanical');
      await t.pump();
      await t.tap(find.text('B.E. Mechanical'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Set up A4'));
      await t.runAsync(() async {
        await t.tap(find.text('Set up A4'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await t.pumpAndSettle();
      expect(AppSettings.instance.discipline, '--A4');
      expect(
        {for (final c in box.values) c.id: c.grade1},
        {'CS F111': 9, 'MY F101': 10},
      );
    });

    testWidgets('an address it cannot read asks, and checks the year', (
      t,
    ) async {
      await _pump(
        t,
        DegreeSetupPage(email: 'someone@gmail.com', onDone: () {}),
      );
      expect(find.text('Change'), findsNothing);
      for (final c in Campus.values) {
        expect(find.text(c.label), findsOneWidget);
      }
      await t.enterText(find.byType(TextField), '19x87');
      await t.pump();
      expect(find.text('1987'), findsOneWidget, reason: 'digits only');
      expect(find.text('Not a batch year'), findsOneWidget);
      await t.enterText(find.byType(TextField), '2024');
      await t.pump();
      expect(find.text('Not a batch year'), findsNothing);
    });

    testWidgets('a BITS address fixes campus and batch: nothing to change', (
      t,
    ) async {
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      expect(find.text('FROM YOUR SIGN-IN'), findsOneWidget);
      expect(find.text('Change'), findsNothing);
      expect(find.text('Hyderabad'), findsNothing, reason: 'no campus pills');
      expect(find.text('Batch year'), findsNothing);
      expect(find.text('2023 batch'), findsOneWidget);
    });

    testWidgets('a higher degree is not asked single or dual', (t) async {
      await _pump(
        t,
        DegreeSetupPage(
          email: 'h20240456@hyderabad.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      expect(find.text('Dual degree'), findsNothing);
      expect(find.text('Hyderabad'), findsOneWidget);
    });

    testWidgets('2+2 is shown but cannot be picked', (t) async {
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      expect(find.text('2+2'), findsOneWidget);
      await t.tap(find.text('2+2'));
      await t.pump();
      expect(find.textContaining('still being built'), findsOneWidget);
    });

    testWidgets('2+2 shows the notice and keeps the choice', (t) async {
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      expect(find.byType(Notice), findsNothing);
      await t.tap(find.text('2+2'));
      await t.pump();
      expect(find.byType(Notice), findsOneWidget);
      expect(find.text('Single degree'), findsOneWidget);
    });

    testWidgets('button waits for the programme', (t) async {
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      final button = t.widget<PrimaryButton>(find.byType(PrimaryButton));
      expect(button.onPressed, isNull);
      expect(button.label, 'Pick your degree');
    });

    testWidgets('second degree lists only B.E.', (t) async {
      await _pump(
        t,
        DegreeSetupPage(
          email: 'f20230123@goa.bits-pilani.ac.in',
          onDone: () {},
        ),
      );
      await t.tap(find.text('Dual degree'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^DUAL DEGREE')));
      await t.pumpAndSettle();
      await t.tap(find.text('M.Sc. Economics'));
      await t.pumpAndSettle();

      await t.tap(find.bySemanticsLabel(RegExp('^DISCIPLINE')));
      await t.pumpAndSettle();
      expect(find.text('B3'), findsNothing);
      expect(find.text('A7'), findsOneWidget);
    });

    testWidgets('setup ends with the install offer, unless installed', (
      t,
    ) async {
      await _pump(t, ErpImportPage(onDone: () {}, installable: true));
      await t.scrollUntilVisible(find.text('Install'), 200);
      expect(find.text('Install Pointer'), findsOneWidget);
      await _pump(t, ErpImportPage(onDone: () {}, installable: false));
      expect(find.text('Install Pointer'), findsNothing);
      // Settings' import is not the end of setup.
      await _pump(t, const ErpImportPage(installable: true));
      expect(find.text('Install Pointer'), findsNothing);
      await _pump(
        t,
        ErpImportPage(onDone: () {}, installable: true),
        size: const Size(320, 640),
        scale: 2,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('fits 320, 768, 1440 and 200% text', (t) async {
      for (final (size, scale) in const [
        (Size(320, 640), 1.0),
        (Size(768, 1024), 1.0),
        (Size(1440, 900), 1.0),
        (Size(320, 640), 2.0),
      ]) {
        await _pump(
          t,
          DegreeSetupPage(
            email: 'f20230123@goa.bits-pilani.ac.in',
            onDone: () {},
          ),
          size: size,
          scale: scale,
        );
        expect(t.takeException(), isNull, reason: '$size $scale');
        await _pump(t, const ErpImportPage(), size: size, scale: scale);
        expect(t.takeException(), isNull, reason: 'import $size $scale');
        expect(find.text('YOUR DATA'), findsOneWidget);
        expect(find.textContaining('Skip'), findsNothing);
      }
    });
  });
}

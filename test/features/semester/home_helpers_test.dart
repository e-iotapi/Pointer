import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/semester/home_helpers.dart';
import 'package:cgpa_calculator/home_page.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Course _c(String id, {String sem = '1-1', String disc = 'A7'}) => Course(
  title: 'T$id',
  sem: sem,
  id: id,
  grade1: 10,
  grade2: 8,
  discipline: disc,
  credits: 3,
  elective: '',
);

/// Opens [open] from a button and returns what it resolves to after [tap].
Future<T?> _run<T>(
  WidgetTester t,
  Future<T> Function(BuildContext) open,
  String tap, {
  void Function()? check,
}) async {
  T? result;
  await t.pumpWidget(
    MaterialApp(
      theme: AppPalette.light.materialTheme,
      home: Builder(
        builder:
            (c) => TextButton(
              onPressed: () async => result = await open(c),
              child: const Text('open'),
            ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  check?.call();
  await t.tap(find.text(tap));
  await t.pumpAndSettle();
  return result;
}

void main() {
  group('homeNavIds and homeNextProfile', () {
    test('Offshoot shown and hidden', () {
      expect(homeNavIds(true), [1, 2, 3, 4, 0]);
      expect(homeNavIds(false), [1, 2, 3, 0]);
    });

    test('clamps at both ends', () {
      expect(homeNextProfile(1, -1, true), isNull);
      expect(homeNextProfile(1, 1, true), 2);
      expect(homeNextProfile(3, 1, true), 4);
      expect(homeNextProfile(4, 1, true), isNull);
      expect(homeNextProfile(3, 1, false), isNull);
      expect(homeNextProfile(3, -1, false), 2);
    });
  });

  group('homeVisibleCourses', () {
    final all = [
      _c('a', disc: 'A7'),
      _c('b', disc: 'B3'),
      _c('c', disc: '--'),
      _c('d', disc: 'A7', sem: '1-2'),
      _c('e', disc: 'C1'),
    ];
    List<String> ids(String discipline) => [
      for (final c in homeVisibleCourses(
        all,
        sem: '1-1',
        discipline: discipline,
      ))
        c.id,
    ];

    test('both halves count, wrong semester and discipline do not', () {
      expect(ids('B3A7'), ['a', 'b']);
    });

    test('BUG-40: "--" shows as the first half and as the second', () {
      expect(ids('--A7'), ['a', 'c']);
      expect(ids('A7--'), ['a', 'c']);
    });
  });

  test('homeNavDestination labels, icons and tour ids', () {
    final want = {
      1: (Icons.home_outlined, 'Actual', 'nav.1'),
      2: (Icons.bar_chart_rounded, 'Expected', 'nav.2'),
      3: (Icons.open_in_full_rounded, 'Compare', 'nav.3'),
      4: (Icons.workspace_premium_outlined, 'Offshoot', 'nav.4'),
      0: (Icons.more_horiz_rounded, 'More', 'nav.0'),
    };
    for (final MapEntry(:key, :value) in want.entries) {
      final d = homeNavDestination(
        key,
        profile1: 'Actual',
        profile2: 'Expected',
      );
      expect((d.icon, d.label, d.tourId), value, reason: 'id $key');
    }
  });

  test('semesterExportRows: profile 1 is grade1, others grade2', () {
    final cs = [_c('a')];
    expect(semesterExportRows(cs, profile: 1), [
      {'credits': 3.0, 'name': 'Ta', 'grade': 10},
    ]);
    expect(semesterExportRows(cs, profile: 2), [
      {'credits': 3.0, 'name': 'Ta', 'grade': 8},
    ]);
  });

  test('updatedComparePair', () {
    expect(updatedComparePair(current: (1, 2), slot: 0, profile: 3), (
      a: 3,
      b: 2,
    ));
    expect(updatedComparePair(current: (1, 2), slot: 1, profile: 3), (
      a: 1,
      b: 3,
    ));
    expect(updatedComparePair(current: (1, 2), slot: 0, profile: 2), (
      a: 2,
      b: 1,
    ));
    expect(updatedComparePair(current: (1, 2), slot: 1, profile: 1), (
      a: 2,
      b: 1,
    ));
  });

  group('showCopyProfileDialog', () {
    const names = ['Actual', 'Expected', 'Compare A', 'Compare B', 'Five'];
    Future<int?> open(BuildContext c) => showCopyProfileDialog(
      c,
      targetProfile: 3,
      names: names,
      count: 5,
      isEmpty: (id) => id == 4 || id == 3,
    );

    testWidgets('offers non-empty others and returns the pick', (t) async {
      expect(await _run(t, open, 'Expected'), 2);
    });

    testWidgets('skips empty profiles and the target; Start empty is null', (
      t,
    ) async {
      void check() {
        expect(find.text('Start Compare A from…'), findsOneWidget);
        expect(find.text('Actual'), findsOneWidget);
        expect(find.text('Five'), findsOneWidget);
        expect(find.text('Compare B'), findsNothing);
        expect(find.text('Compare A'), findsNothing);
      }

      expect(await _run(t, open, 'Start empty', check: check), isNull);
    });
  });

  group('confirmClearSemesterDialog', () {
    testWidgets('Clear is true', (t) async {
      expect(await _run(t, confirmClearSemesterDialog, 'Clear'), isTrue);
    });
    testWidgets('Cancel is false', (t) async {
      expect(await _run(t, confirmClearSemesterDialog, 'Cancel'), isFalse);
    });
  });
}

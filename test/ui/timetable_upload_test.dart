// Controls > Timetable > Upload: the three steps with a fake PDF pick, a fake reader and an
// in-memory publish; the unreadable-row gate; and the screens as ui_check cards.
@Tags(['ui_render'])
library;

import 'dart:convert';

import 'package:cgpa_calculator/admin/timetable_upload.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/timetable/timetable_tool.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fake_timetable.dart';
import '../helpers/fonts.dart';

Map<String, dynamic> _course(String t) => {
  't': t,
  'sec': [
    {
      'ty': 'L',
      'no': 1,
      'prof': ['A Teacher'],
      'slots': [
        {'d': 1, 's': 540, 'e': 590},
      ],
    },
  ],
};

/// What the reader returns, as `TimetableTool` parses it.
String extractJson({
  List<Map<String, Object?>> checks = const [],
  List<Map<String, Object?>> fix = const [],
  bool canPublish = true,
}) => jsonEncode({
  'ok': true,
  'pdf': {'campus': 'goa', 'sem': '2026-2'},
  'doc': {
    'v': 1,
    'sem': '2026-2',
    'campus': 'goa',
    'hours': {
      '1': [480, 530],
    },
    'examSlots': <String, Object?>{},
    'events': <Object?>[],
    'courses': {
      'AAA F111': _course('Intro Widgets'),
      'CCC F311': _course('Gadget Design'),
    },
  },
  'chunks': [
    {
      'AAA F111': _course('Intro Widgets'),
      'CCC F311': _course('Gadget Design'),
    },
  ],
  'stats': {'courses': 2, 'sections': 412, 'events': 0},
  'report': {
    'checks': [
      {
        'level': 'ok',
        'id': 'catalog',
        'title': 'All course codes exist in the catalogue',
        'detail': <String>[],
      },
      ...checks,
    ],
    'fix': fix,
    'diff': {'added': 18, 'removed': 4, 'changed': 37},
    'canPublish': canPublish,
  },
});

const _warn = {
  'level': 'warn',
  'id': 'room',
  'title': 'Two courses have no room',
  'detail': ['CS F111 L2', 'MATH F112 T4'],
};
const _noRoom = {
  'level': 'warn',
  'id': 'norooms',
  'title': '2 sections have no room (allowed)',
  'detail': <String>[],
  'items': ['AAA F111|L1', 'CCC F311|L1'],
};
const _error = {
  'level': 'error',
  'id': 'campus',
  'title': 'The PDF is for another campus',
  'detail': ['The cover says Hyderabad'],
};
const _fixes = [
  {
    'page': 12,
    'line': 40,
    'text': 'CS F211 L1 M W 3 4 F102 A TEACHER',
    'why': 'no time found',
  },
  {'page': 31, 'line': 7, 'text': '??? T2 Th 5', 'why': 'no course code'},
];

class _Calls {
  final published = <Map<String, Object?>>[];
  final packs = <String>[];
}

TimetableTool _tool(
  String json,
  _Calls calls, {
  String? sem = '2026-2',
  List<Map<String, dynamic>> Function(Map courses)? pack,
}) => TimetableTool(
  call: (fn, args) async {
    switch (fn) {
      case 'semOf':
        return jsonEncode(sem);
      case 'extract':
        return json;
      case 'pack':
        calls.packs.add(args.first);
        final courses = jsonDecode(args.first) as Map;
        final out = pack?.call(courses) ?? [Map<String, dynamic>.from(courses)];
        return jsonEncode({'ok': true, 'chunks': out});
      case 'recheck':
        // The reader's checks, reduced to the one warning this test is about.
        final courses = (jsonDecode(args.first) as Map)['courses'] as Map;
        final left = [
          for (final e in courses.entries)
            for (final sec in (e.value as Map)['sec'] as List)
              if ((sec as Map)['room'] == null)
                '${e.key}|${sec['ty']}${sec['no']}',
        ];
        return jsonEncode({
          'ok': true,
          'report': {
            'checks': [
              if (left.isNotEmpty)
                {
                  ..._noRoom,
                  'title': '${left.length} sections have no room (allowed)',
                  'items': left,
                },
            ],
            'diff': {'added': 18, 'removed': 4, 'changed': 38},
            'canPublish': true,
          },
        });
    }
    throw StateError(fn);
  },
);

Widget _page(
  _Calls calls,
  String json, {
  Future<String?> Function()? read,
  String? sem = '2026-2',
  List<Map<String, dynamic>> Function(Map courses)? pack,
  Future<int> Function()? onPublish,
}) => TimetableUpload(
  campus: 'goa',
  read: read ?? () async => '[]',
  tool: _tool(json, calls, sem: sem, pack: pack),
  today: DateTime(2026, 12, 14),
  publish: ({
    required campus,
    required sem,
    required doc,
    required chunks,
    live,
  }) async {
    calls.published.add({
      'campus': campus,
      'sem': sem,
      'chunks': chunks,
      'live': live,
    });
    return onPublish == null ? 6 : await onPublish();
  },
);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    await seedTimetableDocs(sharedDb);
  });

  Future<void> pump(WidgetTester t, Widget page) async {
    roleStore = RoleStore(sharedDb, me: As.admin.email, myName: As.admin.name);
    myRoles.value = As.admin.roles;
    t.view.physicalSize = const Size(780, 3200);
    t.view.devicePixelRatio = 2;
    addTearDown(() {
      t.view.reset();
      roleStore = null;
      myRoles.value = MyRoles.none;
    });
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      MaterialApp(theme: AppPalette.light.materialTheme, home: page),
    );
    await settle(t);
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).first);
    await t.tap(find.text(text).first);
    await settle(t);
  }

  Future<void> toCheck(WidgetTester t) async {
    await tapText(t, 'Choose the timetable PDF');
    await tapText(t, 'Check file');
  }

  bool? enabled(WidgetTester t, String label) =>
      t
          .widget<PrimaryButton>(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(PrimaryButton),
            ),
          )
          .onPressed !=
      null;

  Future<void> enter(WidgetTester t, List<String> v) async {
    final f = find.byType(TextField);
    for (final (i, s) in v.indexed) {
      if (s.isEmpty) continue;
      await t.ensureVisible(f.at(i));
      await t.enterText(f.at(i), s);
    }
  }

  testWidgets(
    'step 1 pre-selects the semester the cover names; cancel does nothing',
    (t) async {
      final calls = _Calls();
      await pump(
        t,
        _page(calls, extractJson(), read: () async => null, sem: '2027-1'),
      );
      expect(find.text('2026-27 Sem 1'), findsNothing);
      expect(find.text('Choose the timetable PDF'), findsOneWidget);
      await tapText(t, 'Choose the timetable PDF');
      expect(find.text('Choose the timetable PDF'), findsOneWidget);
      expect(enabled(t, 'Check file'), isFalse);
    },
  );

  testWidgets('a read that throws shows the message and stays on step 1', (
    t,
  ) async {
    await pump(
      t,
      _page(_Calls(), extractJson(), read: () async => throw 'Not a PDF'),
    );
    await tapText(t, 'Choose the timetable PDF');
    expect(
      find.textContaining('Could not read that PDF. Not a PDF'),
      findsOneWidget,
    );
    expect(find.text('Upload'), findsOneWidget);
  });

  testWidgets('the cover pre-selects the semester', (t) async {
    await pump(t, _page(_Calls(), extractJson(), sem: '2027-1'));
    await tapText(t, 'Choose the timetable PDF');
    expect(find.text('2027-28 Sem 1'), findsOneWidget);
  });

  testWidgets('an ERROR row blocks Publish; WARN does not', (t) async {
    await pump(
      t,
      _page(_Calls(), extractJson(checks: [_error], canPublish: false)),
    );
    await toCheck(t);
    expect(
      find.text('412 sections · +18 new · −4 removed · 37 changed'),
      findsOneWidget,
    );
    expect(
      find.textContaining('The PDF is for another campus'),
      findsOneWidget,
    );
    expect(enabled(t, 'Publish to Goa'), isFalse);

    await pump(t, _page(_Calls(), extractJson(checks: [_warn])));
    await toCheck(t);
    expect(find.text('WARN'), findsOneWidget);
    expect(enabled(t, 'Publish to Goa'), isTrue);
  });

  testWidgets('publish: confirm text, the live chunks, the success notice', (
    t,
  ) async {
    final calls = _Calls();
    await pump(t, _page(calls, extractJson(checks: [_warn])));
    await toCheck(t);
    await tapText(t, 'Publish to Goa');
    expect(
      find.text('Replace the live timetable for Goa students?'),
      findsOneWidget,
    );
    // Nothing unreadable: no sentence about rows.
    expect(find.textContaining('unreadable'), findsNothing);
    expect(calls.published, isEmpty);
    await tapText(t, 'Publish');
    expect(calls.published, hasLength(1));
    final p = calls.published.single;
    expect(p['sem'], '2026-2');
    expect(p['live'], isNull); // another semester than the live 2026-1
    expect((p['chunks'] as List), hasLength(1));
    expect(
      find.text(
        'Goa timetable published. Students get it next time they open the app.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('replacing the live semester hands the publisher its chunks', (
    t,
  ) async {
    final calls = _Calls();
    await pump(t, _page(calls, extractJson(), sem: '2026-1'));
    await toCheck(t);
    await tapText(t, 'Publish to Goa');
    await tapText(t, 'Publish');
    expect(calls.published.single['live'], isA<List>());
  });

  testWidgets('a failed publish stays on step 2 with Retry', (t) async {
    var n = 0;
    final calls = _Calls();
    await pump(
      t,
      _page(
        calls,
        extractJson(),
        onPublish: () async => ++n == 1 ? throw 'permission-denied' : 7,
      ),
    );
    await toCheck(t);
    await tapText(t, 'Publish to Goa');
    await tapText(t, 'Publish');
    expect(find.textContaining('Not allowed'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tapText(t, 'Retry');
    await tapText(t, 'Publish');
    expect(find.textContaining('timetable published'), findsOneWidget);
  });

  group('fixing warnings before publishing', () {
    testWidgets('a section edit shrinks the warning; Publish sends the edit', (
      t,
    ) async {
      final calls = _Calls();
      await pump(t, _page(calls, extractJson(checks: [_noRoom])));
      await toCheck(t);
      expect(find.text('2 sections have no room (allowed)'), findsOneWidget);
      expect(
        find.text(
          'Tap a warning, then a section, to fix it before publishing.',
        ),
        findsOneWidget,
      );
      await tapText(t, '2 sections have no room (allowed)');
      await tapText(t, 'AAA F111 · L1');
      expect(find.text('Fix L1 · AAA F111'), findsOneWidget);
      await enter(t, ['', '', '', 'F102']);
      await tapText(t, 'Save to draft');
      expect(find.text('1 sections have no room (allowed)'), findsOneWidget);
      expect(find.textContaining('38 changed'), findsOneWidget);
      expect(calls.published, isEmpty);

      await tapText(t, 'Publish to Goa');
      await tapText(t, 'Publish');
      final chunks = calls.published.single['chunks'] as List;
      final courses = (chunks.single as Map)['courses'] as Map;
      expect(
        ((courses['AAA F111'] as Map)['sec'] as List).single['room'],
        'F102',
      );
      expect(
        ((courses['CCC F311'] as Map)['sec'] as List).single['room'],
        isNull,
      );
    });

    testWidgets('fixing the last section removes the warning', (t) async {
      await pump(t, _page(_Calls(), extractJson(checks: [_noRoom])));
      await toCheck(t);
      await tapText(t, '2 sections have no room (allowed)');
      for (final id in ['AAA F111', 'CCC F311']) {
        await tapText(t, '$id · L1');
        await enter(t, ['', '', '', 'F102']);
        await tapText(t, 'Save to draft');
      }
      expect(find.textContaining('sections have no room'), findsNothing);
      expect(
        find.text(
          'Tap a warning, then a section, to fix it before publishing.',
        ),
        findsNothing,
      );
    });

    testWidgets('a warning without section items is not tappable', (t) async {
      await pump(t, _page(_Calls(), extractJson(checks: [_warn])));
      await toCheck(t);
      await tapText(t, 'Two courses have no room');
      expect(find.text('Save to draft'), findsNothing);
      expect(find.textContaining('Tap a warning'), findsNothing);
    });
  });

  group('unreadable rows', () {
    Future<void> enterFirst(WidgetTester t) async {
      await tapText(t, 'CS F211 L1 M W 3 4 F102 A TEACHER');
      await enter(t, [
        'cs  f211',
        'Algorithms',
        '1',
        '09:00',
        '09:50',
        'F102',
        'A Teacher',
      ]);
      await tapText(t, 'Mon');
      await tapText(t, 'Wed');
      await tapText(t, 'Add this row');
    }

    testWidgets('Publish waits until each row is entered or skipped', (
      t,
    ) async {
      final calls = _Calls();
      await pump(t, _page(calls, extractJson(fix: _fixes)));
      await toCheck(t);
      expect(
        find.textContaining('Page 12 · line 40 · no time found'),
        findsOneWidget,
      );
      expect(find.textContaining('2 LEFT'), findsOneWidget);
      expect(enabled(t, 'Publish to Goa'), isFalse);

      await enterFirst(t);
      expect(find.text('ENTERED'), findsOneWidget);
      expect(find.textContaining('1 LEFT'), findsOneWidget);
      expect(enabled(t, 'Publish to Goa'), isFalse);

      await tapText(t, '??? T2 Th 5');
      await tapText(t, 'Skip this row');
      expect(find.text('SKIPPED'), findsOneWidget);
      expect(enabled(t, 'Publish to Goa'), isTrue);

      await tapText(t, 'Publish to Goa');
      expect(
        find.textContaining(
          '1 unreadable row was entered by hand and 1 skipped',
        ),
        findsOneWidget,
      );
      await tapText(t, 'Publish');

      // Re-packed through the reader, and the new course is in what is published.
      expect(calls.packs, hasLength(1));
      final chunks = calls.published.single['chunks'] as List;
      final courses = (chunks.single as Map)['courses'] as Map;
      expect(courses.keys, containsAll(['AAA F111', 'CCC F311', 'CS F211']));
      final sec = (courses['CS F211'] as Map)['sec'] as List;
      expect(sec.single, {
        'ty': 'L',
        'no': 1,
        'prof': ['A Teacher'],
        'slots': [
          {'d': 1, 's': 540, 'e': 590},
          {'d': 3, 's': 540, 'e': 590},
        ],
        'room': 'F102',
      });
    });

    testWidgets('a second row for a new course does not ask for the title', (
      t,
    ) async {
      final fix2 = [
        _fixes.first,
        {'page': 13, 'line': 2, 'text': 'CS F211 T1 Th 5', 'why': 'no time'},
      ];
      await pump(t, _page(_Calls(), extractJson(fix: fix2)));
      await toCheck(t);
      await enterFirst(t);
      await tapText(t, 'CS F211 T1 Th 5');
      await enter(t, ['cs f211', '', '1', '10:00', '10:50']);
      await tapText(t, 'Thu');
      await tapText(t, 'Add this row');
      expect(find.text('This course is new: give it a title.'), findsNothing);
      expect(find.text('ENTERED'), findsNWidgets(2));
    });

    testWidgets('an incomplete row is refused with a message', (t) async {
      await pump(t, _page(_Calls(), extractJson(fix: _fixes)));
      await toCheck(t);
      await tapText(t, '??? T2 Th 5');
      await tapText(t, 'Add this row');
      expect(find.text('Enter the course, such as CS F111.'), findsOneWidget);
      await enter(t, ['AAA F111', '', 'x']);
      await tapText(t, 'Add this row');
      expect(find.text('Enter the section number.'), findsOneWidget);
    });

    testWidgets(
      'rows that push a chunk over the limit are re-packed into more chunks',
      (t) async {
        final calls = _Calls();
        await pump(
          t,
          _page(
            calls,
            extractJson(fix: [_fixes.first]),
            // The reader splits one course per chunk.
            pack:
                (c) => [
                  for (final e in c.entries) {e.key: e.value},
                ],
          ),
        );
        await toCheck(t);
        await enterFirst(t);
        await tapText(t, 'Publish to Goa');
        await tapText(t, 'Publish');
        expect((calls.published.single['chunks'] as List), hasLength(3));
        expect(
          (calls.published.single['chunks'] as List).map(
            (c) => (c as Map)['n'],
          ),
          [0, 1, 2],
        );
      },
    );

    testWidgets('a chunk still over the limit is refused, nothing is written', (
      t,
    ) async {
      final calls = _Calls();
      await pump(
        t,
        _page(
          calls,
          extractJson(fix: [_fixes.first]),
          pack:
              (c) => [
                {
                  'BIG F1': {'t': 'x' * ttChunkBytes, 'sec': <Object?>[]},
                },
              ],
        ),
      );
      await toCheck(t);
      await enterFirst(t);
      await tapText(t, 'Publish to Goa');
      await tapText(t, 'Publish');
      expect(calls.published, isEmpty);
      expect(find.textContaining('too big to store'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  // ---- ui_check cards ----------------------------------------------------------
  // 'open' runs after each frame's first render: it walks the screen to the card's state.
  Future<void> walk(WidgetTester t, List<String> taps) async {
    for (final s in taps) {
      await t.ensureVisible(find.text(s).first);
      await t.tap(find.text(s).first);
      await settle(t);
    }
  }

  Future<void> card(
    WidgetTester t,
    String name,
    String json, {
    List<String> taps = const [],
    double tall = 844,
  }) async {
    final errors = await renderScreen(
      t,
      name,
      () => _page(_Calls(), json),
      who: As.admin,
      tall: tall,
      open: (t) => walk(t, taps),
    );
    expect(errors, isEmpty, reason: name);
  }

  const read = ['Choose the timetable PDF'];
  const go = [...read, 'Check file'];
  testWidgets(
    'm_timetable_upload',
    (t) => card(t, 'm_timetable_upload', extractJson(), taps: read),
  );
  testWidgets(
    'm_timetable_check',
    (t) => card(
      t,
      'm_timetable_check',
      extractJson(checks: [_warn]),
      taps: go,
      tall: 900,
    ),
  );
  testWidgets(
    'm_timetable_check_error',
    (t) => card(
      t,
      'm_timetable_check_error',
      extractJson(checks: [_error], canPublish: false),
      taps: go,
    ),
  );
  testWidgets(
    'm_timetable_check_fix',
    (t) => card(
      t,
      'm_timetable_check_fix',
      extractJson(checks: [_warn], fix: _fixes),
      taps: go,
      tall: 1000,
    ),
  );
  testWidgets(
    'm_timetable_check_warn_fix',
    (t) => card(
      t,
      'm_timetable_check_warn_fix',
      extractJson(checks: [_noRoom, _warn]),
      taps: [...go, '2 sections have no room (allowed)'],
      tall: 1000,
    ),
  );
  testWidgets(
    'm_timetable_warn_fix_sheet',
    (t) => card(
      t,
      'm_timetable_warn_fix_sheet',
      extractJson(checks: [_noRoom, _warn]),
      taps: [...go, '2 sections have no room (allowed)', 'AAA F111 · L1'],
      tall: 1000,
    ),
  );
  testWidgets(
    'm_timetable_fix_sheet',
    (t) => card(
      t,
      'm_timetable_fix_sheet',
      extractJson(fix: _fixes),
      taps: [...go, '??? T2 Th 5'],
      tall: 1000,
    ),
  );
}

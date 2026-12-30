// Controls > Timetable > Edit the live semester: search, the section sheet, the draft bar,
// publish (an in-memory double), leaving with edits, and the ui_check cards. Memory only: no Hive.
@Tags(['ui_render'])
library;

import 'package:cgpa_calculator/admin/admin.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/timetable/timetable_admin_store.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fake_timetable.dart';
import '../helpers/fonts.dart';

const _l1 = 'L1 · Mon Wed Fri · 09:00–10:00';

class _Calls {
  final published = <Map<String, Object?>>[];
}

Widget _page(_Calls calls, {String sem = '2026-1'}) => TimetableEdit(
  campus: 'goa',
  sem: sem,
  store: TimetableAdminStore(sharedDb),
  publish: ({
    required campus,
    required sem,
    required doc,
    required chunks,
    required live,
    required editedSections,
  }) async {
    calls.published.add({
      'sem': sem,
      'chunks': chunks,
      'live': live,
      'edited': editedSections,
    });
    return 6;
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

  Future<void> enter(WidgetTester t, int i, String s) async {
    final f = find
        .descendant(
          of: find.byType(FixRowSheet),
          matching: find.byType(TextField),
        )
        .at(i);
    await t.ensureVisible(f);
    await t.enterText(f, s);
  }

  // Sheet fields with the course locked: number, start, end, room, instructor.
  const room = 3, start = 1;

  Future<void> editRoom(WidgetTester t, String to) async {
    await tapText(t, 'AAA F111');
    await tapText(t, _l1);
    await enter(t, room, to);
    await tapText(t, 'Save to draft');
  }

  testWidgets('search finds a course by code or title', (t) async {
    await pump(t, _page(_Calls()));
    expect(find.text('AAA F111'), findsOneWidget);
    expect(find.text('CCC F311'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'gadget');
    await settle(t);
    expect(find.text('AAA F111'), findsNothing);
    expect(find.text('CCC F311'), findsOneWidget);
    expect(find.byType(TimetableEdit), findsOneWidget);
  });

  testWidgets('a room edit shows EDITED, the bar, and publishes one change', (
    t,
  ) async {
    final calls = _Calls();
    await pump(t, _page(calls));
    expect(find.text('Publish'), findsNothing);
    await editRoom(t, 'F202');
    expect(find.text('EDITED'), findsOneWidget);
    expect(
      find.text('1 unpublished change. Students still see the live version.'),
      findsOneWidget,
    );
    await tapText(t, 'Publish');
    expect(find.text('Publish 1 change to Goa students?'), findsOneWidget);
    expect(
      find.textContaining('1 changed, 0 added, 0 removed'),
      findsOneWidget,
    );
    await t.tap(find.text('Publish').last);
    await settle(t);
    final p = calls.published.single;
    expect(p['edited'], 1);
    final chunks = p['chunks'] as List;
    final sec = ((chunks.single as Map)['courses']['AAA F111']['sec'] as List);
    expect((sec.first as Map)['room'], 'F202');
    expect(((chunks.single as Map)['courses']['AAA F111'] as Map)['cr'], 4);
    expect(
      find.text(
        'Goa timetable published. Students get it next time they open the app.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an invalid time is refused and nothing is drafted', (t) async {
    await pump(t, _page(_Calls()));
    await tapText(t, 'AAA F111');
    await tapText(t, _l1);
    await enter(t, start, '05:00');
    await tapText(t, 'Save to draft');
    expect(find.text('Times run from 06:00 to 22:00.'), findsOneWidget);
    expect(find.text('EDITED'), findsNothing);
  });

  testWidgets('add a section and remove one; the counts show', (t) async {
    await pump(t, _page(_Calls()));
    await tapText(t, 'AAA F111');
    await tapText(t, '+ Add a section');
    await enter(t, 0, '2');
    await tapText(t, 'Tue');
    await tapText(t, 'Add to draft');
    await tapText(t, 'T1 · Thu · 11:00–12:00');
    await tapText(t, 'Remove this section');
    expect(find.text('0 changed · 1 added · 1 removed'), findsOneWidget);
    expect(
      find.text('2 unpublished changes. Students still see the live version.'),
      findsOneWidget,
    );
  });

  testWidgets('a removed section shows REMOVED under Changed by me', (t) async {
    await pump(t, _page(_Calls()));
    await tapText(t, 'AAA F111');
    await tapText(t, 'T1 · Thu · 11:00–12:00');
    await tapText(t, 'Remove this section');
    await tapText(t, 'Changed by me · 1');
    expect(find.text('Nothing changed yet.'), findsNothing);
    expect(find.text('REMOVED'), findsOneWidget);
    await tapText(t, 'REMOVED');
    await tapText(t, 'Undo remove');
    expect(find.text('REMOVED'), findsNothing);
  });

  testWidgets('leaving with edits asks first', (t) async {
    await pump(t, const SizedBox());
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => _page(_Calls())));
    await settle(t);
    await editRoom(t, 'F303');
    await nav.maybePop();
    await settle(t);
    expect(find.text('Leave without publishing?'), findsOneWidget);
    await tapText(t, 'Cancel');
    expect(find.byType(TimetableEdit), findsOneWidget);
    await nav.maybePop();
    await settle(t);
    await tapText(t, 'Leave');
    expect(find.byType(TimetableEdit), findsNothing);
  });

  testWidgets('an old semester cannot be edited; home has one Edit', (t) async {
    await pump(t, _page(_Calls(), sem: '2025-2'));
    expect(find.text('Only the live semester can be edited.'), findsOneWidget);
    await pump(
      t,
      TimetableHome(campus: 'goa', store: TimetableAdminStore(sharedDb)),
    );
    expect(find.text('Edit'), findsOneWidget);
  });

  // ---- ui_check cards ----------------------------------------------------------
  Future<void> card(
    WidgetTester t,
    String name,
    Future<void> Function(WidgetTester) walk,
  ) async {
    final errors = await renderScreen(
      t,
      name,
      () => _page(_Calls()),
      who: As.admin,
      open: walk,
    );
    expect(errors, isEmpty, reason: name);
  }

  Future<void> edited(WidgetTester t) async {
    await tapText(t, 'AAA F111');
    await tapText(t, _l1);
    await enter(t, room, 'F202');
    await tapText(t, 'Save to draft');
  }

  testWidgets('m_timetable_edit', (t) => card(t, 'm_timetable_edit', edited));
  testWidgets(
    'm_timetable_section_sheet',
    (t) => card(t, 'm_timetable_section_sheet', (t) async {
      await tapText(t, 'AAA F111');
      await tapText(t, _l1);
    }),
  );
  testWidgets(
    'm_timetable_edit_removed',
    (t) => card(t, 'm_timetable_edit_removed', (t) async {
      await tapText(t, 'AAA F111');
      await tapText(t, 'T1 · Thu · 11:00–12:00');
      await tapText(t, 'Remove this section');
      await tapText(t, 'Changed by me · 1');
    }),
  );
}

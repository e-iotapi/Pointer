// With FIGMA_OUT set, draws the admin home states no other test exports: a CR,
// an owner opened as a president (the lens), and the roster still loading.
// Stems: m_admin_home__<state>_<mode>_<width>.
import 'package:cgpa_calculator/admin/admin.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_data.dart';
import '../../helpers/figma_frames.dart';
import '../../helpers/fonts.dart';
import '../../ui/load_on_open_cards.dart' show HangDb;

void main() {
  setUpAll(() async {
    if (figmaOut == null) return;
    await loadAppFonts();
    await seedAll();
  });
  tearDown(() => viewAs.value = null);

  Future<void> draw(
    WidgetTester t,
    String stem, {
    As who = As.owner,
    Widget Function()? screen,
  }) async {
    final e = await renderScreen(
      t,
      stem,
      screen ?? () => const AdminHome(),
      who: who,
      tall: 900,
    );
    expect(e, isEmpty);
  }

  testWidgets('m_admin_home cr', (t) async {
    if (figmaOut == null) return;
    await draw(t, 'm_admin_home__cr', who: As.cr);
  });

  testWidgets('m_admin_home view_as_role', (t) async {
    if (figmaOut == null) return;
    await draw(
      t,
      'm_admin_home__view_as',
      screen: () {
        // As Open as > department does it.
        viewAs.value = ViewAs(
          RoleDefs.defaults()['president']!,
          at: const Reach(role: 'president', campus: 'goa', dept: 'ELEC'),
        );
        return const AdminHome();
      },
    );
  });

  testWidgets('m_admin_home roster_loading', (t) async {
    if (figmaOut == null) return;
    await draw(
      t,
      'm_admin_home__loading',
      // Every read waits, so the rows keep their plain subtitles.
      screen: () {
        roleStore = RoleStore(HangDb(), me: ownerEmail, myName: 'Owner One');
        return const AdminHome();
      },
    );
  });
}

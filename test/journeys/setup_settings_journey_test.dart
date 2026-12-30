@Tags(['journey'])
library;

// Settings' theme switch survives a reload; an owner previews another
// campus; a president fills RepProfile (a student is sent away from it);
// owner setup gates every route until it is done.
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:cgpa_calculator/features/setup/owner_setup_page.dart';
import 'package:cgpa_calculator/shared/theme/theme_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'harness.dart';

void main() {
  journeyTest('settings: dark theme persists across a reload', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'settings',
      initialRoute: '/settings',
    );
    h.expectRoute('/settings');
    h.check('starts light', () => expect(thm.isDark, isFalse));
    await h.step('switch to Dark', () => h.tapText('Dark'));
    h.check('dark in use and saved', () {
      expect(thm.isDark, isTrue);
      expect(Hive.box('settingsBox').get('selected_theme'), 'Black');
    });
    await h.reload();
    h.expectRoute('/settings');
    h.check('still dark after the reload', () {
      expect(AppSettings.instance.theme, 'Black');
      expect(thm.isDark, isTrue);
    });
    await h.step('back to Light', () => h.tapText('Light'));
    h.check('light saved', () {
      expect(Hive.box('settingsBox').get('selected_theme'), 'White');
    });
  });

  journeyTest('campus preview: an owner views Hyderabad', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'campus-preview',
      as: As.owner,
      initialRoute: '/campus',
    );
    h.expectRoute('/campus');
    h.expectVisible('Pick a campus');
    await h.step('pick Hyderabad', () => h.tapText('Hyderabad'));
    h.check('the viewed campus moved', () => expect(viewCampus(), 'hyderabad'));
    await h.step(
      'Representatives follows it',
      () => h.go('/more/representatives'),
    );
    h.check('header names Hyderabad', () {
      expect(find.textContaining('HYDERABAD'), findsWidgets);
    });
  });

  journeyTest('welcome: a president saves contact details', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'welcome',
      as: As.president,
      initialRoute: '/welcome',
    );
    h.expectRoute('/welcome');
    h.expectVisible('Contact details');
    await h.step('fill and save', () async {
      await h.enterText(
        h.fieldUnder('YOUR NAME, AS STUDENTS SEE IT'),
        'Meera Iyer',
      );
      await h.enterText(
        h.fieldUnder('PHONE NUMBER · REQUIRED'),
        '+91 98765 43210',
      );
      await h.tapText('Save');
    });
    h.check('contact written', () {
      expect(
        h.db.writesTo(RegExp('staffContacts|directory|repIndex')),
        isNotEmpty,
        reason: '${h.db.summary()}',
      );
    });
  });

  journeyTest('welcome: a student is sent Home', (t) async {
    final h = await JourneyHarness.boot(t, flow: 'welcome');
    await h.step('open /welcome', () => h.go('/welcome'));
    h.expectRoute('/home');
    h.expectAbsent('Contact details');
  });

  journeyTest('owner setup gates every route until done', (t) async {
    final h = await JourneyHarness.boot(
      t,
      flow: 'owner-setup',
      as: As.owner,
      afterSeed: () => ownerSetupDue.value = true,
    );
    h.expectRoute('/setup/owner');
    await h.step('another route is still gated', () => h.go('/calendar'));
    h.expectRoute('/setup/owner');
    await h.step('pick Goa and continue', () async {
      await h.tapText('Goa');
      await h.enterText(find.byType(EditableText).first, '2023');
      await h.tapText('Continue');
    });
    h.check('gate lifted', () => expect(ownerSetupDue.value, isFalse));
    h.expectRoute('/home');
    h.check('campus saved', () {
      expect(Hive.box('settingsBox').get('campus'), 'goa');
    });
    await h.reload();
    h.expectRoute('/home');
  });
}

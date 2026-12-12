import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'dart:io';

import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/features/setup/degree_setup_page.dart';
import 'package:cgpa_calculator/features/setup/owner_setup_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  test('owner setup saves campus and batch', () async {
    final dir = await Directory.systemTemp.createTemp('hive_owner');
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
      AppSettings.instance.campus = null;
    });
    await saveCampusAndBatch(Campus.pilani, 2022);
    final box = Hive.box('settingsBox');
    expect(box.get('campus'), 'pilani');
    expect(box.get('batch'), 22);
    expect(AppSettings.instance.campus, Campus.pilani);
    expect(AppSettings.instance.batch, 22);
  });

  test('a non-BITS owner lands on owner setup', () {
    const owner = MyRoles(email: 'owner.pointer@example.com', owner: true);
    expect(ownerSetupNeeded(owner, owner.email, null), isTrue);
    expect(ownerSetupNeeded(owner, owner.email, 'goa'), isFalse);
    expect(
      ownerSetupNeeded(owner, 'f20230123@goa.bits-pilani.ac.in', null),
      isFalse,
    );
    expect(
      ownerSetupNeeded(
        const MyRoles(email: 'x@example.com'),
        'x@example.com',
        null,
      ),
      isFalse,
    );
    ownerSetupDue.value = true;
    addTearDown(() => ownerSetupDue.value = false);
    expect(profileGate(Routes.home), '/setup/owner');
    expect(profileGate(Routes.ownerSetup), isNull);
  });
}

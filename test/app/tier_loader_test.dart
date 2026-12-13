import 'dart:async';

import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/tier_loader.dart';
import 'package:flutter_test/flutter_test.dart';

/// A module whose library records when its load starts and finishes.
class _Lib {
  _Lib(this.id, this.log, {this.fail = false}) {
    lib = DeferredLib(() async {
      log.add('start $id');
      gate = Completer<void>();
      await gate.future;
      log.add('end $id');
      if (fail) throw StateError('offline');
    });
  }
  final String id;
  final List<String> log;
  final bool fail;
  late final DeferredLib lib;
  late Completer<void> gate;
  FeatureModule get module => FeatureModule(id: id, lib: lib);
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  // Tiers (tier_map.g.dart): calendar, stats 1; reviews, resources 2; admin 2, grant-gated.
  test('tier 1 loads together, then tier 2; not before the delay', () async {
    final log = <String>[];
    final cal = _Lib('calendar', log), stats = _Lib('stats', log);
    final rev = _Lib('reviews', log);
    final run = loadTiers(
      mods: [cal.module, stats.module, rev.module],
      delay: const Duration(milliseconds: 20),
      online: () => true,
    );
    await settle();
    expect(log, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(log, ['start calendar', 'start stats']); // parallel, tier 1 only
    cal.gate.complete();
    await settle();
    expect(log, isNot(contains('start reviews'))); // waits for the whole tier
    stats.gate.complete();
    await settle();
    expect(log.last, 'start reviews');
    rev.gate.complete();
    await run;
  });

  test(
    'a failure is dropped, the tier goes on, a later tap loads again',
    () async {
      final log = <String>[];
      final cal = _Lib('calendar', log, fail: true), rev = _Lib('reviews', log);
      final run = loadTiers(
        mods: [cal.module, rev.module],
        delay: Duration.zero,
        online: () => true,
      );
      await settle();
      cal.gate.complete();
      await settle();
      rev.gate.complete();
      await run; // no throw
      final again = cal.lib.load(); // the tap
      await settle();
      expect(log.where((e) => e == 'start calendar'), hasLength(2));
      cal.gate.complete();
      await expectLater(again, throwsStateError);
    },
  );

  test('an early tap joins the load in flight', () async {
    final log = <String>[];
    final cal = _Lib('calendar', log);
    final run = loadTiers(
      mods: [cal.module],
      delay: Duration.zero,
      online: () => true,
    );
    await settle();
    final tap = cal.lib.load();
    cal.gate.complete();
    await tap;
    await run;
    expect(log.where((e) => e.startsWith('start')), hasLength(1));
  });

  test('admin waits for the roles, then loads only with a grant', () async {
    for (final granted in [true, false]) {
      final log = <String>[];
      final admin = _Lib('admin', log), cal = _Lib('calendar', log);
      final roles = Completer<void>();
      final run = loadTiers(
        mods: [admin.module, cal.module],
        rolesReady: roles.future,
        hasGrant: () => granted,
        delay: Duration.zero,
        online: () => true,
      );
      await settle();
      cal.gate.complete();
      await settle();
      expect(log, isNot(contains('start admin'))); // roles not settled yet
      roles.complete();
      await settle();
      expect(log.contains('start admin'), granted);
      if (granted) admin.gate.complete();
      await run;
    }
  });

  test('a student tier-2 module does not wait for the roles', () async {
    final log = <String>[];
    final res = _Lib('resources', log), admin = _Lib('admin', log);
    final roles = Completer<void>();
    final run = loadTiers(
      mods: [res.module, admin.module],
      rolesReady: roles.future,
      hasGrant: () => false,
      delay: Duration.zero,
      online: () => true,
    );
    await settle();
    await settle();
    expect(log, contains('start resources')); // roles not settled yet
    res.gate.complete();
    roles.complete();
    await run;
    expect(log, isNot(contains('start admin')));
  });

  test('offline loads nothing', () async {
    final log = <String>[];
    final cal = _Lib('calendar', log);
    await loadTiers(
      mods: [cal.module],
      delay: Duration.zero,
      online: () => false,
    );
    expect(log, isEmpty);
  });
}

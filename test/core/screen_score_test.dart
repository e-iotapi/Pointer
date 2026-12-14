import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/app/router.dart' show appRoutes;
import 'package:cgpa_calculator/app/screen_observer.dart';
import 'package:cgpa_calculator/app/tier_map.g.dart' show tierOf;
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _day = 86400000;

void main() {
  late int now;
  late Map<String, Map> disk;
  late int writes;
  ScreenScore make() => ScreenScore(
    load: () => disk,
    save: (k, v) {
      writes++;
      disk[k] = v;
    },
    nowMs: () => now,
  );
  setUp(() {
    now = 100 * _day;
    disk = {};
    writes = 0;
  });

  test('decay: 7 days halves, 14 days quarters', () {
    final s = make()..add('calendar');
    expect(s.score('calendar'), 1);
    now += 7 * _day;
    expect(s.score('calendar'), closeTo(0.5, 1e-9));
    now += 7 * _day;
    expect(s.score('calendar'), closeTo(0.25, 1e-9));
  });

  test('visits add, and a visit decays the old score first', () {
    final s =
        make()
          ..add('stats')
          ..add('stats')
          ..add('stats');
    expect(s.score('stats'), 3);
    now += 7 * _day;
    s.add('stats');
    expect(s.score('stats'), closeTo(2.5, 1e-9));
  });

  test('throttle: one Hive write a minute per screen', () {
    final s = make();
    s.add('marks');
    s.add('marks');
    s.add('reviews');
    expect(writes, 2);
    now += 61000;
    s.add('marks');
    expect(writes, 3);
    expect(disk['use.marks'], {'s': 3.0, 't': 100});
  });

  test('a new instance reads what was saved; top ranks by decayed score', () {
    make()
      ..add('a')
      ..add('b');
    now += 7 * _day;
    final s = make()..add('b');
    expect(s.top(5), ['b', 'a']);
    expect(s.top(1), ['b']);
    expect(s.top(5, min: 1.4), ['b']);
  });

  test('read before the box opens: nothing latched, stored score kept', () {
    Map? store;
    final s = ScreenScore(
      load: () => store,
      save: (k, v) => disk[k] = v,
      nowMs: () => now,
    );
    expect(s.score('a'), 0);
    store = {
      'use.a': {'s': 4.0, 't': 100},
    };
    expect(s.score('a'), 4);
    s.add('a');
    expect(s.score('a'), 5);
  });

  test('reset clears memory; a visit after starts from 0', () {
    store() => <String, Map>{};
    final s =
        ScreenScore(load: store, save: (k, v) {}, nowMs: () => now)
          ..add('a')
          ..add('a');
    expect(s.score('a'), 2);
    s.reset();
    expect(s.score('a'), 0);
    s.add('a');
    expect(s.score('a'), 1);
  });

  test('a backwards clock does not grow the score; bad entries ignored', () {
    disk = {
      'use.a': {'s': 2.0, 't': 110},
      'use.b': {'s': double.nan, 't': 100},
      'use.c': {'s': -3.0, 't': 100},
    };
    final s = make();
    expect(s.score('a'), 2);
    expect(s.top(5), ['a']);
  });

  test('screenIds is independent of module order', () {
    Map<String, String?> byId(List<FeatureModule> m) {
      final ids = screenIds(m, appRoutes);
      final o = <String, String?>{};
      for (final id in ['resources', 'reviews', 'contribute', 'more']) {
        final mod = modules.where((x) => x.id == id);
        o[id] =
            mod.isEmpty || mod.first.routes.isEmpty
                ? null
                : ids[mod.first.routes.first];
      }
      for (final x in modules) {
        for (final r in x.moreRoutes) {
          o['more:${x.id}'] = ids[r];
        }
      }
      return o;
    }

    final fwd = byId(modules);
    expect(byId(modules.reversed.toList()), fwd);
    for (final x in modules.where((x) => x.moreRoutes.isNotEmpty)) {
      expect(fwd['more:${x.id}'], x.id);
    }
  });

  test('routes map to module ids', () {
    final ids = screenIds(modules, appRoutes);
    String? of(String path) {
      GoRoute? find(Iterable<RouteBase> rs) {
        for (final r in rs) {
          if (r is GoRoute && r.path == path) return r;
          final f = find(r.routes);
          if (f != null) return f;
        }
        return null;
      }

      final r = find(appRoutes);
      return r == null ? null : ids[r];
    }

    expect(of('course/:id'), 'marks');
    expect(of('/calendar') ?? of('calendar'), 'calendar');
    expect(of('/home'), 'home');
    expect(of('welcome'), isNull);
    expect(Routes.resources, '/more/resources');
    expect(
      ids.values.toSet().difference({...modules.map((m) => m.id), 'home'}),
      isEmpty,
    );
  });

  test('export: fixed ids only, x100 ints, at; null when empty', () {
    final s = make();
    expect(s.export(['marks', 'stats']), isNull);
    s
      ..add('marks')
      ..add('marks')
      ..add('zzz');
    now += 7 * _day;
    expect(s.export(['marks', 'stats']), {'marks': 100, 'at': 107});
  });

  test(
    'restore on a fresh device; no-op once it has scores; bad input skipped',
    () {
      final src =
          make()
            ..add('marks')
            ..add('marks')
            ..add('stats');
      final use = src.export(['marks', 'stats'])!;
      disk = {};
      final fresh =
          make()
            ..restore({...use, 'tour': 5, 'stats': 'x'}, ['marks', 'stats']);
      expect(fresh.score('marks'), 2);
      expect(fresh.score('stats'), 0);
      expect(fresh.score('tour'), 0);
      expect(disk['use.marks'], {'s': 2.0, 't': 100});
      fresh.restore({'marks': 900, 'at': 100}, ['marks']);
      expect(fresh.score('marks'), 2);
      make().restore('junk', ['marks']);
    },
  );

  test('resetAll after restore: a new account does not inherit scores', () {
    final s = make()..restore({'marks': 300, 'at': 100}, ['marks']);
    expect(s.score('marks'), 3);
    s.reset();
    disk.clear();
    expect(s.seen, isFalse);
  });

  test('a tierOf id missing from useKeys is left out of export, no throw', () {
    final s = make()..add('newmodule');
    expect(s.export(['newmodule']), isNull);
    s.add('marks');
    expect(s.export(['newmodule', 'marks']), {'marks': 100, 'at': 100});
    expect(
      () => make().restore({'newmodule': 5, 'at': 1}, ['newmodule']),
      returnsNormally,
    );
  });

  test('soft check: tierOf ids not yet in useKeys (not a failure)', () {
    final missing = tierOf.keys.toSet().difference(useKeys);
    if (missing.isNotEmpty) {
      // ignore: avoid_print
      print(
        'NOTE: add to useKeys and firestore/rules/16_user_data.rules: $missing',
      );
    }
  });
}

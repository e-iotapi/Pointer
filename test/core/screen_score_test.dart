import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/app/router.dart' show appRoutes;
import 'package:cgpa_calculator/app/screen_observer.dart';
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
}

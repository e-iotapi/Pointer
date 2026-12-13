import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/module_registry.dart';
import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Widget _w(BuildContext _) => const SizedBox.shrink();

MoreEntry _more(String id, int order) =>
    MoreEntry(id: id, order: order, builder: _w);

void main() {
  test('module ids are unique', () {
    final ids = [for (final m in modules) m.id];
    expect(ids.toSet().length, ids.length);
  });

  test('moreEntries sort by order; ties keep the module order', () {
    final mods = [
      FeatureModule(id: 'a', moreEntries: [_more('a1', 2), _more('a2', 1)]),
      FeatureModule(id: 'b', moreEntries: [_more('b1', 1), _more('b2', 2)]),
    ];
    expect([for (final e in moreEntries(mods)) e.id], ['a2', 'b1', 'a1', 'b2']);
  });

  test('a module with no calendar sources adds none; ids must be unique', () {
    expect(calendarSourcesOf([const FeatureModule(id: 'a')]).all, isEmpty);
    expect(calendarSourcesOf().all, isEmpty);
  });

  test('settingsEntries sort by section, then order', () {
    final mods = [
      FeatureModule(
        id: 'a',
        settingsEntries: [
          SettingsEntry(
            id: 'x',
            order: 1,
            section: SettingsSection.data,
            builder: _w,
          ),
          SettingsEntry(
            id: 'y',
            order: 9,
            section: SettingsSection.roles,
            builder: _w,
          ),
        ],
      ),
    ];
    expect([for (final e in settingsEntries(mods)) e.id], ['y', 'x']);
  });

  testWidgets('a module route mounts under Home; its bare page resolves', (
    tester,
  ) async {
    final m = FeatureModule(
      id: 'fake',
      routes: [GoRoute(path: 'fake', builder: (_, _) => const Text('on fake'))],
      bare: {'/fake': (_, _) => const Text('bare fake')},
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: Routes.home,
          builder: (_, _) => const Text('home'),
          routes: [...m.routes],
        ),
      ],
    );
    await tester.pumpWidget(
      WidgetsApp.router(routerConfig: router, color: const Color(0xFF000000)),
    );
    router.go('${Routes.home}fake');
    await tester.pumpAndSettle();
    expect(find.text('on fake'), findsOneWidget);
    m.bare.forEach(registerBarePage);
    expect(barePage('/fake'), isA<Text>());
  });

  test('the stats module owns /stats and the Home Stats button', () {
    final home = homeEntries();
    expect([for (final e in home) e.id], contains('stats'));
    final stats = modules.firstWhere((m) => m.id == 'stats');
    expect((stats.routes.single as GoRoute).path, 'stats');
    expect(stats.bare.keys, contains(Routes.stats));
  });

  test('feature modules own the pages the More hub opens', () {
    List<String> paths(String id) => [
      for (final r in modules.firstWhere((m) => m.id == id).moreRoutes)
        (r as GoRoute).path,
    ];
    expect(paths('resources'), ['resources']);
    expect(paths('contribute'), ['leaderboard', 'contribute']);
    expect(paths('reviews'), ['reviews']);
    final marks = modules.firstWhere((m) => m.id == 'marks');
    expect((marks.routes.single as GoRoute).path, 'course/:id');
  });

  test('the More cards come out in the hub order', () {
    expect(
      [for (final e in moreEntries()) e.id],
      ['reviews', 'resources', 'contribute', 'leaderboard'],
    );
  });

  test('each module registers the bare pages its routes need', () {
    final bare = {for (final m in modules) ...m.bare};
    for (final k in [
      Routes.resources,
      Routes.reviews,
      Routes.contribute,
      Routes.contributeApply,
      Routes.contributeAdd,
      '/course/:id',
    ]) {
      expect(bare.keys, contains(k));
    }
  });

  test('the W4d modules own their routes and bare pages', () {
    String path(String id, int i) =>
        (modules.firstWhere((m) => m.id == id).routes[i] as GoRoute).path;
    expect(path('roles', 0), 'roles');
    expect(path('setup', 0), 'setup/owner');
    expect(path('setup', 1), 'campus');
    expect(path('settings', 0), 'settings');
    final bare = {for (final m in modules) ...m.bare}.keys;
    expect(bare, containsAll([Routes.welcome, Routes.roles, Routes.openAs]));
    expect(bare, contains(Routes.previewCampus));
  });

  test('settings rows: the same ids in today\'s order', () {
    expect(
      [for (final e in settingsEntries()) e.id],
      ['show_offshoot', 'replay_tour', 'erp_import'],
    );
    expect(
      [for (final e in settingsEntries()) e.section],
      [SettingsSection.app, SettingsSection.app, SettingsSection.data],
    );
  });

  test('Replay the tour is hidden for a role holder, shown for a student', () {
    final replay = settingsEntries().firstWhere((e) => e.id == 'replay_tour');
    expect(replay.visible(), isTrue);
    viewAs.value = ViewAs.student;
    addTearDown(() => viewAs.value = null);
    expect(replay.visible(), isFalse);
  });

  test('every bare page stands for a real route', () {
    // The bare registry is the widget-test stand-in for the router, so each
    // of its patterns must be a path the router really has.
    String norm(String p) => p.replaceAll(RegExp(r':[^/]+'), ':');
    final real = <String>{};
    void walk(List<RouteBase> rs, String prefix) {
      for (final r in rs.whereType<GoRoute>()) {
        final full = '$prefix/${r.path}'.replaceAll('//', '/');
        real.add(norm(full));
        walk(r.routes, full);
      }
    }

    walk(appRoutes, '');
    for (final m in modules) {
      for (final k in m.bare.keys) {
        expect(real, contains(norm(k)), reason: '${m.id}: $k has no route');
      }
    }
  });

  test('the router has every module route once', () {
    final paths = <String>[];
    void walk(List<RouteBase> rs, String prefix) {
      for (final r in rs.whereType<GoRoute>()) {
        final full = '$prefix/${r.path}'.replaceAll('//', '/');
        paths.add(full);
        walk(r.routes, full);
      }
    }

    walk(appRoutes, '');
    expect(paths.toSet().length, paths.length);
    for (final m in modules) {
      for (final r in m.routes.whereType<GoRoute>()) {
        expect(paths, contains('/${r.path}'), reason: m.id);
      }
    }
  });
}

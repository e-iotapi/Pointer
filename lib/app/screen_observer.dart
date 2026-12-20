import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:go_router/go_router.dart';

/// Route to screen id: the owning module's id, or `home` for Home and its
/// tabs. A small closed set (C5 lists it in the rules), never a URL or a
/// course id. The first module to claim a route wins, so a page More mounts
/// from `moreRoutes` counts for its own module, not for `more`.
Map<RouteBase, String> screenIds(
  List<FeatureModule> mods,
  List<RouteBase> top,
) {
  final out = <RouteBase, String>{};
  void claim(Iterable<RouteBase> rs, String id) {
    for (final r in rs) {
      if (out.containsKey(r)) continue;
      out[r] = id;
      claim(r.routes, id);
    }
  }

  // More's pages first, so the result does not depend on module order.
  for (final m in mods) {
    claim(m.moreRoutes, m.id);
  }
  for (final m in mods) {
    claim(m.routes, m.id);
  }
  // Home's own pages (`welcome`) stay unscored: only the top-level routes.
  for (final r in top) {
    out.putIfAbsent(r, () => 'home');
  }
  return out;
}

/// The screen id open now (null before the first route).
String? openScreen;

/// Counts a visit each time the open screen changes to another route.
void scoreScreens(GoRouter router, Map<RouteBase, String> ids) {
  RouteBase? last;
  router.routerDelegate.addListener(() {
    final cfg = router.routerDelegate.currentConfiguration;
    if (cfg.isEmpty) return;
    final r = cfg.last.route;
    if (r == last) return;
    last = r;
    final id = ids[r];
    openScreen = id;
    if (id != null) ScreenScore.visit(id);
  });
}

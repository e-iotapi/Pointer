import 'dart:io';

import 'package:cgpa_calculator/app/router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Feature folders with no module: nothing in them adds a route, an entry, a
/// bare page or a prefetch.
const moduleless = {
  'auth': 'sign-in widgets used by main; no route or entry of its own',
  'semester': 'the Home tab body and its widgets; Home mounts it directly',
};

final _link = RegExp(
  r'''^\s*(?:import|export)\s+['"]package:cgpa_calculator/(features|admin)/(\w+)/''',
  multiLine: true,
);

void main() {
  final listed = RegExp(
    r"features/(\w+)/(\w+)_module\.dart",
  ).allMatches(File('lib/app/features.dart').readAsStringSync());

  test('every feature folder has a listed module or a reason', () {
    final listedIds = {for (final m in listed) m[1]!};
    for (final d
        in Directory('lib/features').listSync().whereType<Directory>()) {
      final f = d.path.split('/').last;
      if (moduleless.containsKey(f)) {
        expect(
          File('${d.path}/${f}_module.dart').existsSync(),
          isFalse,
          reason: '$f has a module: drop it from moduleless',
        );
      } else {
        expect(
          File('${d.path}/${f}_module.dart').existsSync(),
          isTrue,
          reason: '$f needs ${f}_module.dart or a moduleless entry',
        );
        expect(listedIds, contains(f), reason: '$f is not in features.dart');
      }
    }
  });

  test('features.dart lists only modules whose file exists', () {
    for (final m in listed) {
      expect(m[1], m[2], reason: m[0]);
      expect(File('lib/${m[0]}').existsSync(), isTrue, reason: m[0]);
    }
  });

  test('a feature imports no other feature, admin imports no feature', () {
    final bad = <String>[];
    for (final root in ['lib/features', 'lib/admin']) {
      for (final f in Directory(root).listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final own = root == 'lib/admin' ? null : f.path.split('/')[2];
        for (final m in _link.allMatches(f.readAsStringSync())) {
          if (m[1] == 'features' && m[2] != own) {
            bad.add('${f.path}: ${m[0]!.trim()}');
          }
        }
      }
    }
    expect(bad, isEmpty);
  });

  test('route paths are unique', () {
    final seen = <String>{};
    void walk(List<RouteBase> rs, String at) {
      for (final r in rs) {
        if (r is! GoRoute) continue;
        final p =
            r.path.startsWith('/')
                ? r.path
                : '${at == '/' ? '' : at}/${r.path}';
        expect(seen.add(p), isTrue, reason: 'duplicate $p');
        walk(r.routes, p);
      }
    }

    walk(appRoutes, '/');
  });
}

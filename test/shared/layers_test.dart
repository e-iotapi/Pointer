import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('kit layers', () {
    test('shared imports no admin, and from app only routes', () {
      final link = RegExp(
        r'''^\s*(?:import|export)\s+['"]package:cgpa_calculator/(admin|app)/([^'"]*)['"]''',
        multiLine: true,
      );
      final bad = <String>[];
      for (final f in Directory('lib/shared').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        for (final m in link.allMatches(f.readAsStringSync())) {
          if (m[1] == 'app' && m[2] == 'routes.dart') continue;
          bad.add('${f.path}: ${m[0]!.trim()}');
        }
      }
      expect(bad, isEmpty);
    });

    test('features, app, shared and core import nothing from admin', () {
      // The router's deferred admin.dart is the one allowed edge.
      final link = RegExp(
        r'''^\s*(?:import|export)\s+['"]package:cgpa_calculator/admin/''',
        multiLine: true,
      );
      final bad = <String>[];
      final files = [
        for (final d in ['lib/features', 'lib/shared', 'lib/core', 'lib/app'])
          ...Directory(d).listSync(recursive: true),
        ...Directory('lib').listSync(),
      ];
      for (final f in files) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path == 'lib/app/router.dart') continue;
        if (link.hasMatch(f.readAsStringSync())) bad.add(f.path);
      }
      expect(bad, isEmpty);
    });

    test('features import from app only routes, module and module_registry', () {
      // tour.dart reads the router handle and role paths (debt: W4).
      final link = RegExp(
        r'''^\s*(?:import|export)\s+['"]package:cgpa_calculator/app/(\w+)\.dart''',
        multiLine: true,
      );
      final bad = <String>[];
      for (final f in Directory('lib/features').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path == 'lib/features/tour/tour.dart') continue;
        for (final m in link.allMatches(f.readAsStringSync())) {
          if (!{'routes', 'module', 'module_registry'}.contains(m[1])) {
            bad.add(f.path);
          }
        }
      }
      expect(bad, isEmpty);
    });

    test('the theme lives in shared/theme', () {
      expect(Directory('lib/app/theme').existsSync(), isFalse);
      for (final n in [
        'circle_reveal',
        'palette',
        'screen_cover',
        'screen_cover_stub',
        'screen_cover_web',
        'tokens',
      ]) {
        expect(
          File('lib/shared/theme/$n.dart').existsSync(),
          isTrue,
          reason: n,
        );
      }
    });
  });

  group('feature layers (interim, W2g; deleted when modules land in W4)', () {
    final link = RegExp(
      r'''^\s*(?:import|export)\s+['"]package:cgpa_calculator/(features|admin)/(\w+)/''',
      multiLine: true,
    );

    test('admin imports no feature', () {
      final bad = <String>[];
      for (final f in Directory('lib/admin').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        for (final m in link.allMatches(f.readAsStringSync())) {
          if (m[1] == 'features') bad.add('${f.path}: ${m[0]!.trim()}');
        }
      }
      expect(bad, isEmpty);
    });

    test('a feature imports another feature only from the listed files', () {
      // The aggregator screens (more, settings, tour) plus the measured
      // exceptions that wait for modules: resources and reviews open the
      // contributor prompt, setup opens the ERP import.
      const allowed = {
        'more',
        'settings',
        'tour',
        'resources/resources_page.dart',
        'reviews/reviews_home.dart',
        'setup/degree_setup_page.dart',
      };
      final bad = <String>[];
      for (final f in Directory('lib/features').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final rel = f.path.substring('lib/features/'.length);
        final own = rel.split('/').first;
        if (allowed.contains(own) || allowed.contains(rel)) continue;
        for (final m in link.allMatches(f.readAsStringSync())) {
          if (m[1] == 'features' && m[2] != own) {
            bad.add('${f.path}: ${m[0]!.trim()}');
          }
        }
      }
      expect(bad, isEmpty);
    });
  });
}

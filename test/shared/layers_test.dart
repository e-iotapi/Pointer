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
}

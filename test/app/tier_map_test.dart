import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Keeps lib/app/tier_map.g.dart honest until CI runs the generator itself.
void main() {
  test('tier_map.g.dart is current (node tools/tiers/gen.mjs --check)', () {
    final r = Process.runSync('node', ['tools/tiers/gen.mjs', '--check']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}

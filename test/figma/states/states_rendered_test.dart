// With FIGMA_OUT set, every state in tools/figma/design/states.toml marked
// `rendered = true` must have a tree for light and dark at 390, 768 and 1440.
// Run the other tests under test/figma/states and the screen tests first.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../helpers/figma_frames.dart';

void main() {
  test('states_rendered', () {
    final out = figmaOut;
    if (out == null) return;
    final lines = File('tools/figma/design/states.toml').readAsLinesSync();
    final stem = RegExp(r'stem = "([^"]+)", rendered = true');
    final missing = <String>[];
    for (final l in lines) {
      final s = stem.firstMatch(l)?.group(1);
      if (s == null) continue;
      for (final mode in ['light', 'dark']) {
        for (final w in ['390', '768', '1440']) {
          // The semester tabs are named sem_<mode>_<tab>_<width>.
          final name =
              s == 'sem_actual' ? 'sem_${mode}_actual_$w' : '${s}_${mode}_$w';
          if (!File('$out/trees/$name.json').existsSync()) missing.add(name);
        }
      }
    }
    expect(missing, isEmpty, reason: 'no tree for: ${missing.join(', ')}');
  });
}

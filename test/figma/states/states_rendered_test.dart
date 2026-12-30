// With FIGMA_OUT set, every state in tools/figma/design/states.toml marked
// `rendered = true` must have a tree for light and dark at 390, 768 and 1440.
// Run the other tests under test/figma/states and the screen tests first.
// Without it, each such stem must be named in a test under test/ (the state
// tests or the screen tests), so a state cannot be listed and forgotten.
@Tags(['figma_export'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../helpers/figma_frames.dart';

// The semester tabs are drawn by test/semester/semester_screenshots_test.dart,
// which builds their stems from the palette, the mode and the width.
const _needle = {
  'sem_actual': r"'sem_${palette.name.toLowerCase()}_${mode.name}_",
};

void main() {
  test('states_rendered', () {
    final out = figmaOut;
    final lines = File('tools/figma/design/states.toml').readAsLinesSync();
    final stem = RegExp(r'stem = "([^"]+)", rendered = true');
    if (out == null) {
      final code = [
        for (final f in Directory('test').listSync(recursive: true))
          if (f is File &&
              f.path.endsWith('.dart') &&
              !f.path.endsWith('states_rendered_test.dart'))
            f.readAsStringSync(),
      ].join('\n');
      final stems = [
        for (final l in lines)
          if (stem.firstMatch(l)?.group(1) case final s?) s,
      ];
      expect(stems, isNotEmpty);
      expect(
        stems.where((s) => !code.contains(_needle[s] ?? "'$s'")),
        isEmpty,
        reason: 'no test draws these states',
      );
      return;
    }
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

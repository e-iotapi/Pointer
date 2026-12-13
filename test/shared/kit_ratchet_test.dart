import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Screens use the kit: hard-coded colours, fonts and shapes in lib/features,
// lib/admin and lib/shared/calendar (moved out of the calendar page) are
// counted against ratchet.toml (UI-07, HEALTH-04). Equal, not just no-higher. Anything the kit lacks goes into lib/shared.
final _patterns = <String, RegExp>{
  'kit_hard_colors': RegExp(
    r'Color\(0x|Color\.fromARGB|Color\.fromRGBO|Color\.from\(|Colors\.(?!transparent\b)[A-Za-z]',
  ),
  'kit_hard_fonts': RegExp(
    r'fontFamily\s*:|GoogleFonts|(?<![A-Za-z])TextStyle\(|fontSize\s*:|fontWeight\s*:|letterSpacing\s*:',
  ),
  'kit_hard_shapes': RegExp(
    r'Radius\.circular\(\s*[0-9]|BoxShadow\(|RoundedRectangleBorder|StadiumBorder|CircleBorder|BeveledRectangleBorder|Border\.all\(',
  ),
};

final _decl = RegExp(
  r'^(?:(?:abstract|final|sealed|base|interface|mixin)\s+)*(?:class|enum)\s+([A-Z]\w*)',
  multiLine: true,
);

List<File> _files(String dir, {bool skipGenerated = false}) => [
  for (final f in Directory(dir).listSync(recursive: true))
    if (f is File &&
        f.path.endsWith('.dart') &&
        !(skipGenerated && f.path.endsWith('.g.dart')))
      f,
];

int? _baseline(String key) {
  final m = RegExp(
    '^$key\\s*=\\s*(\\d+)',
    multiLine: true,
  ).firstMatch(File('ratchet.toml').readAsStringSync());
  return m == null ? null : int.parse(m[1]!);
}

/// Offending `file:line` entries per category.
Map<String, List<String>> _scan() {
  final out = {for (final k in _patterns.keys) k: <String>[]};
  for (final f in [
    ..._files('lib/features'),
    ..._files('lib/admin'),
    ..._files('lib/shared/calendar'),
  ]) {
    final lines = f.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('//')) continue;
      _patterns.forEach((k, re) {
        if (re.hasMatch(lines[i])) out[k]!.add('${f.path}:${i + 1}');
      });
    }
  }
  return out;
}

List<String> _duplicates() {
  final where = <String, Set<String>>{};
  for (final f in _files('lib', skipGenerated: true)) {
    for (final m in _decl.allMatches(f.readAsStringSync())) {
      (where[m[1]!] ??= {}).add(f.path);
    }
  }
  return [
    for (final e in where.entries)
      if (e.value.length > 1) '${e.key}: ${e.value.join(', ')}',
  ];
}

void _check(String key, List<String> found) {
  final base = _baseline(key);
  if (base == null) fail('add `$key = N` to ratchet.toml [ratchet]');
  final n = found.length;
  if (n > base) {
    fail(
      '$key is $n, baseline $base: use a lib/shared/widgets widget or a token '
      'instead of a hard-coded colour, font or shape (UI-07, HEALTH-04)\n'
      '${found.take(10).join('\n')}',
    );
  }
  if (n < base) fail('$key is $n, baseline $base: lower it in ratchet.toml');
}

void main() {
  group('kit ratchet', () {
    final scan = _scan();
    for (final k in _patterns.keys) {
      test(k, () => _check(k, scan[k]!));
    }
    test(
      'kit_duplicate_names',
      () => _check('kit_duplicate_names', _duplicates()),
    );
    test('the scan sees the files', () {
      expect(
        _files('lib/features').length + _files('lib/admin').length,
        greaterThan(100),
      );
      for (final k in _patterns.keys) {
        expect(scan[k], isNotEmpty, reason: k);
      }
      // Duplicates are 0 now, so check the declaration scan itself still
      // finds classes: a broken _decl would otherwise pass as "0 duplicates".
      expect(
        _files(
          'lib',
          skipGenerated: true,
        ).expand((f) => _decl.allMatches(f.readAsStringSync())).length,
        greaterThan(100),
      );
    });
  });
}

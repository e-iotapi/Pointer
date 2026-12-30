@Tags(['ui_render'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'gallery_entries.dart';

/// Public shared widgets with no gallery entry, and why (none expected).
const exempt = <String, String>{
  'TimetableView': 'a screen that loads one timetable from Firestore',
};

/// Files whose widgets are all in [exempt].
const exemptFiles = {'timetable_view'};

void main() {
  test('every public shared widget has a gallery entry', () {
    final listed = {for (final e in galleryEntries) ...e.classes};
    final re = RegExp(
      r'^class ([A-Z]\w*)(?:<[^>]*>)? extends (?:StatelessWidget|StatefulWidget)',
      multiLine: true,
    );
    final missing = <String>[];
    for (final f in Directory('lib/shared/widgets').listSync()) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in re.allMatches(f.readAsStringSync())) {
        final n = m[1]!;
        if (!listed.contains(n) && !exempt.containsKey(n)) missing.add(n);
      }
    }
    expect(
      missing,
      isEmpty,
      reason: 'add them to test/ui/gallery_entries.dart',
    );
  });

  test('one entry per file in lib/shared/widgets', () {
    final files =
        Directory('lib/shared/widgets')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .where((f) => !f.path.endsWith('.g.dart'))
            .map((f) => f.uri.pathSegments.last.replaceAll('.dart', ''))
            .toSet();
    final want = files.difference(exemptFiles);
    expect({for (final e in galleryEntries) e.name}, want);
    expect(galleryEntries.length, want.length);
  });
}

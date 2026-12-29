// Characterization for the approvals/professors part-file split: the pure
// helpers behave as before and the moved widgets still come from the same
// libraries (approvals.dart, professors.dart) that callers import.
import 'package:cgpa_calculator/admin/approvals.dart';
import 'package:cgpa_calculator/admin/professors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('nameWithUsername', () {
    test(
      'both known',
      () => expect(nameWithUsername('Asha', 'ash'), 'Asha (ash)'),
    );
    test('name only', () => expect(nameWithUsername('Asha', ''), 'Asha'));
    test('username only', () => expect(nameWithUsername('', 'ash'), 'ash'));
    test('neither', () => expect(nameWithUsername('', ''), ''));
  });

  test('ContribPage order and labels are unchanged', () {
    expect(ContribPage.values.map((p) => p.label), [
      'Applications',
      'Links',
      'Contributors',
      'Activity log',
    ]);
  });

  test('presets are unchanged', () {
    expect(reasonPresets, [
      'Needs access',
      'Wrong course',
      'Not useful',
      'Other',
    ]);
    expect(declinePresets.last, 'Other');
    expect(noUsername, 'a contributor');
  });

  test('moved widgets are still exported by their original libraries', () {
    final Iterable<Widget> moved = [
      const ApplicationsPage(campus: 'goa', dept: 'CS'),
      const ContribLinksPage(),
      const ContribListPage(),
      const ContribLogPage(),
      const ProfessorMerge(campus: 'goa', dept: 'CS'),
    ];
    expect(moved.map((w) => w.runtimeType.toString()), [
      'ApplicationsPage',
      'ContribLinksPage',
      'ContribListPage',
      'ContribLogPage',
      'ProfessorMerge',
    ]);
  });
}

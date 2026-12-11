import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _moved = {
  'SectionLabel': 'section_label',
  'RowGroup': 'row_group',
  'NavRow': 'nav_row',
  'ScopeChip': 'scope_chip',
  'Note': 'note',
  'ChoicePills': 'choice_pills',
  'LabelRow': 'label_row',
  'SelectRow': 'select_row',
  'TextLink': 'text_link',
  'AmberPill': 'amber_pill',
  'InkCard': 'ink_card',
  'IconTile': 'icon_tile',
  'MiniChip': 'mini_chip',
};

void main() {
  group('kit files', () {
    test('admin/widgets.dart declares none of the moved widgets', () {
      final text = File('lib/admin/widgets.dart').readAsStringSync();
      for (final name in _moved.keys) {
        expect(
          RegExp('class $name\\b').hasMatch(text),
          isFalse,
          reason: '$name moved to lib/shared/widgets',
        );
      }
    });

    test('each moved widget has its own file, declared once', () {
      _moved.forEach((name, file) {
        final text = File('lib/shared/widgets/$file.dart').readAsStringSync();
        expect(
          RegExp('class $name\\b').allMatches(text).length,
          1,
          reason: '$file.dart declares $name once',
        );
      });
    });

    test('admin/widgets.dart declares none of the load and date helpers', () {
      final text = File('lib/admin/widgets.dart').readAsStringSync();
      for (final p in [
        r'class TierTag\b',
        r'class Loaded\b',
        r'\bago\(',
        r'\bshortDay\(',
        r'\bproblem\(',
      ]) {
        expect(RegExp(p).hasMatch(text), isFalse, reason: p);
      }
    });
  });
}

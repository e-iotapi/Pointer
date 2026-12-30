// With FIGMA_OUT set, writes a Figma tree for every gallery variant
// (kit_<entry>_<i>_<mode>_390) and for the app shell (tpl_shell_<mode>_<width>).
// Without it the same widgets are pumped and checked for errors; nothing is written.
//
//   FIGMA_OUT=build/figma_out flutter test test/figma/export_kit_test.dart
@Tags(['figma_export'])
library;

import 'package:cgpa_calculator/shared/layout/responsive.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_nav.dart';
import 'package:cgpa_calculator/shared/widgets/code_badge.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/figma_frames.dart';
import '../helpers/fonts.dart';
import '../ui/gallery_entries.dart';

// Widgets small by nature: the ListView would stretch them to the full width, so they sit top left at their own size (UnconstrainedBox: an Align would still hand the widget the full width as its maximum, and some stretch to it).
// Cards, rows, fields, headers and dialogs keep the full width.
const _small = {
  'grade_chip',
  'tag_badge',
  'code_badge',
  'mini_chip',
  'stars',
  'choice_pills',
  'count_badge',
  'count_pill',
  'tier_tag',
  'retired_tag',
  'scope_chip',
  'pill_button',
  'amber_pill',
  'outlined_pill',
  'circle_icon_button',
  'icon_tile',
  'text_link',
  'pointer_mark',
};

// The words the app puts on a tag (lib/core/grading/average_sources.dart, publish_page.dart), not the enum name.
const _tagWord = {
  TagTone.official: 'OFFICIAL',
  TagTone.yours: 'YOURS',
  TagTone.updated: 'UPDATED',
  TagTone.fromParts: 'FROM PARTS',
  TagTone.dropped: 'DROPPED',
  TagTone.confirm: 'CONFIRM',
};

// These two ask for a bounded width (`expand`, `equal`): they keep the full width.
const _full = {'pill_button_4', 'choice_pills_1'};

// Stress variants of the gallery (a 26-character label, 'A-long-code-28-characters-xx', 'A long profile name'): they test overflow, not the design.
// Drawn, they would become a version (CodeBadge look=2, AppNav choices=3) or a sample. Every AppNav variant uses the long name.
const stressVariants = {
  'amber_pill': {1},
  'app_card': {3},
  'app_nav': {0, 1, 2},
  'card_row': {1},
  'choice_pills': {3},
  'code_badge': {5},
  'count_badge': {3},
  'count_pill': {2},
  'mini_chip': {2},
  'nav_row': {1},
  'pill_button': {4},
  'scope_chip': {3},
  'section_label': {1},
  'select_row': {3},
  'tag_badge': {6},
  'text_link': {1},
  'tier_tag': {3},
};

Widget _sample(String entry, int i, Widget v) {
  if (v is TagBadge && v.text == v.tone.name) {
    v = TagBadge(_tagWord[v.tone]!, tone: v.tone);
  }
  return _small.contains(entry) && !_full.contains('${entry}_$i')
      ? UnconstrainedBox(alignment: Alignment.topLeft, child: v)
      : v;
}

// Exporting: every mode and width through renderScreen. Otherwise one light
// pump at 390 (a full render per variant costs about 40 s), errors returned.
Future<List<String>> _draw(
  WidgetTester t,
  String stem,
  Widget Function() screen, {
  required List<Frame> frames,
}) async {
  if (figmaOut != null) return renderScreen(t, stem, screen, frames: frames);
  t.view.physicalSize = const Size(390, 844) * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(theme: AppPalette.light.materialTheme, home: screen()),
  );
  final ex = t.takeException();
  return [if (ex != null) '$ex'.split('\n').first];
}

void main() {
  test('stress variants point at real gallery variants', () {
    final by = {for (final e in galleryEntries) e.name: e.variants.length};
    for (final k in stressVariants.entries) {
      expect(by.containsKey(k.key), isTrue, reason: k.key);
      for (final i in k.value) {
        expect(i < by[k.key]!, isTrue, reason: '${k.key}_$i');
      }
    }
    expect(stressVariants['code_badge'], {CodeTone.values.length});
    expect(stressVariants['tag_badge'], {TagTone.values.length});
    expect(stressVariants['count_badge'], {CountTone.values.length});
  });

  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
  });

  for (final e in galleryEntries) {
    testWidgets('kit_${e.name}', (t) async {
      for (final (i, v) in e.variants.indexed) {
        if (stressVariants[e.name]?.contains(i) ?? false) continue;
        final errors = await _draw(
          t,
          'kit_${e.name}_$i',
          () => Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(Space.gutter),
              children: [_sample(e.name, i, v)],
            ),
          ),
          frames: const [('390', Size(390, 844), 1)],
        );
        expect(errors, isEmpty, reason: '${e.name}_$i');
      }
    });
  }

  // The gallery has no C- chip; its pictures stay as they are, so this one is drawn here.
  testWidgets('kit_grade_chip_c_minus', (t) async {
    final errors = await _draw(
      t,
      'kit_grade_chip_c_minus_0',
      () => Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(Space.gutter),
          children: [_sample('grade_chip', 0, const GradeChip('C-'))],
        ),
      ),
      frames: const [('390', Size(390, 844), 1)],
    );
    expect(errors, isEmpty);
  });

  testWidgets('tpl_shell', (t) async {
    final errors = await _draw(
      t,
      'tpl_shell',
      () => ResponsiveScaffold(
        destinations: const [
          NavDestination(icon: Icons.home_outlined, label: 'Actual'),
          NavDestination(icon: Icons.bar_chart_rounded, label: 'Expected'),
          NavDestination(icon: Icons.open_in_full_rounded, label: 'Compare'),
          NavDestination(icon: Icons.more_horiz_rounded, label: 'More'),
        ],
        selectedIndex: 0,
        onSelected: (_) {},
        body: const Center(child: Text('Body')),
      ),
      frames: const [
        ('390', Size(390, 844), 1),
        ('768', Size(768, 1024), 1),
        ('1440', Size(1440, 900), 1),
      ],
    );
    expect(errors, isEmpty);
  });
}

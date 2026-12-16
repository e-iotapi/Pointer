// With FIGMA_OUT set, writes a Figma tree for every gallery variant
// (kit_<entry>_<i>_<mode>_390) and for the app shell (tpl_shell_<mode>_<width>).
// Without it every test returns at once (a skip would count against the ratchet).
//
//   FIGMA_OUT=build/figma_out flutter test test/figma/export_kit_test.dart
import 'package:cgpa_calculator/shared/layout/responsive.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_nav.dart';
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

Widget _sample(String entry, int i, Widget v) {
  if (v is TagBadge && v.text == v.tone.name)
    v = TagBadge(_tagWord[v.tone]!, tone: v.tone);
  return _small.contains(entry) && !_full.contains('${entry}_$i')
      ? UnconstrainedBox(alignment: Alignment.topLeft, child: v)
      : v;
}

void main() {
  setUpAll(() async {
    if (figmaOut == null) return;
    await loadAppFonts();
    await seedAll();
  });

  for (final e in galleryEntries) {
    testWidgets('kit_${e.name}', (t) async {
      if (figmaOut == null) return;
      for (final (i, v) in e.variants.indexed) {
        await renderScreen(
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
      }
    });
  }

  // The gallery has no C- chip; its pictures stay as they are, so this one is drawn here.
  testWidgets('kit_grade_chip_c_minus', (t) async {
    if (figmaOut == null) return;
    await renderScreen(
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
  });

  testWidgets('tpl_shell', (t) async {
    if (figmaOut == null) return;
    await renderScreen(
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
  });
}

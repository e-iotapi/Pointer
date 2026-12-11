import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/scheme.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('tokens', () {
    test("mint is today's accent family", () {
      for (final p in [AppPalette.light, AppPalette.dark]) {
        final c = AppScheme.mint.of(p.isDark);
        expect(c.accent, p.accent);
        expect(c.hero, p.hero);
        expect(c.onHero, p.onHero);
        expect(c.onHeroMuted, p.onHeroMuted);
      }
    });

    test('withScheme(mint) is the same palette', () {
      expect(
        identical(
          AppPalette.light.withScheme(AppScheme.mint),
          AppPalette.light,
        ),
        isTrue,
      );
      expect(
        identical(AppPalette.dark.withScheme(AppScheme.mint), AppPalette.dark),
        isTrue,
      );
    });

    test('another scheme swaps only the accent family', () {
      const c = SchemeColors(
        accent: Color(0xFF111111),
        hero: Color(0xFF222222),
        onHero: Color(0xFF333333),
        onHeroMuted: Color(0xFF444444),
      );
      const test = AppScheme(id: 'test', label: 'Test', light: c, dark: c);
      final base = AppPalette.light.renamed('White');
      final q = base.withScheme(test);
      expect(q.name, 'White-test');
      expect(q.accent, c.accent);
      expect(q.hero, c.hero);
      expect(q.onHero, c.onHero);
      expect(q.onHeroMuted, c.onHeroMuted);
      expect(q.accent, isNot(base.accent));
      expect(q.hero, isNot(base.hero));
      expect(q.onHero, isNot(base.onHero));
      expect(q.onHeroMuted, isNot(base.onHeroMuted));
      expect(q.background, base.background);
      expect(q.surface, base.surface);
      expect(q.surfaceRaised, base.surfaceRaised);
      expect(q.surfaceSunken, base.surfaceSunken);
      expect(q.text, base.text);
      expect(q.textMuted, base.textMuted);
      expect(q.divider, base.divider);
      expect(q.border, base.border);
      expect(q.outline, base.outline);
      expect(q.icon, base.icon);
      expect(q.inverse, base.inverse);
      expect(q.onInverse, base.onInverse);
      expect(q.navBackground, base.navBackground);
      expect(q.navIcon, base.navIcon);
      expect(q.ahead, base.ahead);
      expect(q.behind, base.behind);
    });

    test('standard style equals the tokens', () {
      const s = AppStyle.standard;
      expect(s.shape.check, Radii.check);
      expect(s.shape.chip, Radii.chip);
      expect(s.shape.badge, Radii.badge);
      expect(s.shape.row, Radii.row);
      expect(s.shape.card, Radii.card);
      expect(s.shape.hero, Radii.hero);
      expect(s.shape.nav, Radii.nav);
      expect(s.text.family, TypeScale.family);
      expect(s.text.display, TypeScale.display);
      expect(s.text.title, TypeScale.title);
      expect(s.text.sheetTitle, TypeScale.sheetTitle);
      expect(s.text.editorial, TypeScale.editorial);
      expect(s.text.section, TypeScale.section);
      expect(s.text.body, TypeScale.body);
      expect(s.text.button, TypeScale.button);
      expect(s.text.gradeChip, TypeScale.gradeChip);
      expect(s.text.label, TypeScale.label);
      expect(s.text.caption, TypeScale.caption);
    });

    testWidgets('the Material theme carries the style', (t) async {
      expect(
        AppPalette.light.materialTheme.extension<AppStyle>(),
        AppStyle.standard,
      );
      late AppStyle got;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              got = AppStyle.of(c);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(got, AppStyle.standard);
    });

    test('ids are unique and the lists are ordered', () {
      expect(AppScheme.all.first.id, 'mint');
      expect(AppStyle.all.first.id, 'standard');
      expect(
        AppScheme.all.map((s) => s.id).toSet().length,
        AppScheme.all.length,
      );
      expect(AppStyle.all.map((s) => s.id).toSet().length, AppStyle.all.length);
    });
  });
}

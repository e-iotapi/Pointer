// WCAG 2.1 AA: text roles >= 4.5:1, non-text UI (outline) >= 3:1, in both
// palettes, against the grounds they are painted on.
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double ratio(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
}

void main() {
  for (final p in [AppPalette.light, AppPalette.dark]) {
    test('${p.name} meets WCAG AA', () {
      final text = {
        'faint': p.faint,
        'textMuted': p.textMuted,
        'accent': p.accent,
        'danger': p.danger,
        'ahead': p.ahead,
        'behind': p.behind,
        'text': p.text,
      };
      final grounds = {
        'background': p.background,
        'surface': p.surface,
        'surfaceSunken': p.surfaceSunken,
      };
      final pairs = <(String, Color, Color, double)>[
        for (final f in text.entries)
          for (final g in grounds.entries)
            ('${f.key}/${g.key}', f.value, g.value, 4.5),
        ('onHero/hero', p.onHero, p.hero, 4.5),
        ('onHeroMuted/hero', p.onHeroMuted, p.hero, 4.5),
        ('onInverse/inverse', p.onInverse, p.inverse, 4.5),
        ('navIcon/navBackground', p.navIcon, p.navBackground, 4.5),
        for (final (n, tone) in [
          ('notice', p.noticeTone),
          ('waiting', p.waitingTone),
          ('rejected', p.rejectedTone),
        ])
          ('${n}Tone', tone.text, tone.fill, 4.5),
        ('outline/background', p.outline, p.background, 3),
        ('outline/surface', p.outline, p.surface, 3),
      ];
      final fails = [
        for (final (n, f, g, min) in pairs)
          if (ratio(f, g) < min) '$n ${ratio(f, g).toStringAsFixed(2)}',
      ];
      expect(fails, isEmpty);
    });
  }
}

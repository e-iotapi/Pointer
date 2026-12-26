import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/scheme.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/theme/tokens.g.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Color _parseColor(Map<String, dynamic> entry) {
  final hex = (entry['hex'] as String).replaceFirst('#', '');
  final alpha = ((entry['alpha'] as num?) ?? 1).toDouble();
  final a = (alpha * 255).round();
  return Color((a << 24) | int.parse(hex, radix: 16));
}

double _relativeLuminance(Color c) {
  double chan(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * chan(c.r) + 0.7152 * chan(c.g) + 0.0722 * chan(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final tokens =
      jsonDecode(File('tools/figma/design/tokens.json').readAsStringSync())
          as Map<String, dynamic>;

  group('tokens.g.dart parity with tools/figma/design/tokens.json', () {
    test('Space, Radii, Sizes match tokens.json', () {
      final space = tokens['space'] as Map<String, dynamic>;
      expect(Space.xxs, space['xxs']);
      expect(Space.xs, space['xs']);
      expect(Space.sm, space['sm']);
      expect(Space.md, space['md']);
      expect(Space.lg, space['lg']);
      expect(Space.xl, space['xl']);
      expect(Space.xxl, space['xxl']);
      expect(Space.xxxl, space['xxxl']);
      expect(Space.gutter, space['gutter']);

      final radii = tokens['radii'] as Map<String, dynamic>;
      expect(Radii.check, radii['check']);
      expect(Radii.chip, radii['chip']);
      expect(Radii.badge, radii['badge']);
      expect(Radii.row, radii['row']);
      expect(Radii.card, radii['card']);
      expect(Radii.hero, radii['hero']);
      expect(Radii.nav, radii['nav']);

      final sizes = tokens['sizes'] as Map<String, dynamic>;
      expect(Sizes.minTouch, sizes['minTouch']);
      expect(Sizes.iconButton, sizes['iconButton']);
      expect(Sizes.pill, sizes['pill']);
      expect(Sizes.pillSmall, sizes['pillSmall']);
      expect(Sizes.gradeChipHeight, sizes['gradeChipHeight']);
      expect(Sizes.gradeChipMinWidth, sizes['gradeChipMinWidth']);
      expect(Sizes.creditBadge, sizes['creditBadge']);
      expect(Sizes.nav, sizes['nav']);
      expect(Sizes.navItem, sizes['navItem']);
    });

    test('TypeScale matches tokens.json exactly', () {
      final ts = tokens['typeScale'] as Map<String, dynamic>;
      expect(TypeScale.family, ts['dartFamily']);
      final styles = ts['styles'] as Map<String, dynamic>;
      final dartStyles = <String, TextStyle>{
        'display': TypeScale.display,
        'title': TypeScale.title,
        'sheetTitle': TypeScale.sheetTitle,
        'editorial': TypeScale.editorial,
        'section': TypeScale.section,
        'body': TypeScale.body,
        'button': TypeScale.button,
        'gradeChip': TypeScale.gradeChip,
        'label': TypeScale.label,
        'caption': TypeScale.caption,
      };
      expect(dartStyles.length, styles.length);
      for (final entry in styles.entries) {
        final spec = entry.value as Map<String, dynamic>;
        final actual = dartStyles[entry.key]!;
        expect(actual.fontFamily, spec['dartFamily'], reason: entry.key);
        expect(
          actual.fontSize,
          (spec['fontSize'] as num).toDouble(),
          reason: entry.key,
        );
        expect(actual.fontWeight?.value, spec['fontWeight'], reason: entry.key);
        final ls = (spec['letterSpacing'] as num?)?.toDouble();
        expect(
          actual.letterSpacing,
          (ls == null || ls == 0) ? null : ls,
          reason: entry.key,
        );
        expect(
          actual.height,
          (spec['lineHeight'] as num?)?.toDouble(),
          reason: entry.key,
        );
      }
    });

    test('AppPalette light and dark roles match tokens.json', () {
      for (final (mode, p) in [
        ('light', AppPalette.light),
        ('dark', AppPalette.dark),
      ]) {
        final map =
            (tokens['palette'] as Map<String, dynamic>)[mode]
                as Map<String, dynamic>;
        final actual = <String, Color>{
          'background': p.background,
          'surface': p.surface,
          'surfaceRaised': p.surfaceRaised,
          'surfaceSunken': p.surfaceSunken,
          'text': p.text,
          'textMuted': p.textMuted,
          'divider': p.divider,
          'border': p.border,
          'outline': p.outline,
          'accent': p.accent,
          'icon': p.icon,
          'inverse': p.inverse,
          'onInverse': p.onInverse,
          'hero': p.hero,
          'onHero': p.onHero,
          'onHeroMuted': p.onHeroMuted,
          'navBackground': p.navBackground,
          'navIcon': p.navIcon,
          'ahead': p.ahead,
          'behind': p.behind,
          'nowLine': p.nowLine,
          'faint': p.faint,
          'danger': p.danger,
          'dangerSoft': p.dangerSoft,
          'sheetFill': p.sheetFill,
          'scrim': p.scrim,
          'chipFill': p.chipFill,
          'closeFill': p.closeFill,
          'noticeToneFill': p.noticeTone.fill,
          'noticeToneText': p.noticeTone.text,
          'waitingToneFill': p.waitingTone.fill,
          'waitingToneText': p.waitingTone.text,
          'rejectedToneFill': p.rejectedTone.fill,
          'rejectedToneText': p.rejectedTone.text,
        };
        expect(actual.length, map.length, reason: mode);
        for (final e in map.entries) {
          expect(
            actual[e.key],
            _parseColor(e.value as Map<String, dynamic>),
            reason: '$mode.${e.key}',
          );
        }
      }
      expect(GeneratedPaletteDark.chipFill, AppPalette.dark.surfaceSunken);
      expect(GeneratedPaletteDark.closeFill, AppPalette.dark.surfaceSunken);
    });

    test('gradeTones match tokens.json in light and dark', () {
      for (final (mode, p) in [
        ('light', AppPalette.light),
        ('dark', AppPalette.dark),
      ]) {
        final map =
            (tokens['gradeTones'] as Map<String, dynamic>)[mode]
                as Map<String, dynamic>;
        for (final e in map.entries) {
          final grade = e.key == 'blank' ? '' : e.key;
          final spec = e.value as Map<String, dynamic>;
          final actual = p.gradeTone(grade);
          expect(
            actual.fill,
            _parseColor(spec['fill'] as Map<String, dynamic>),
            reason: '$mode.$grade.fill',
          );
          expect(
            actual.text,
            _parseColor(spec['text'] as Map<String, dynamic>),
            reason: '$mode.$grade.text',
          );
        }
      }
    });

    test('medals match tokens.json', () {
      final medals = tokens['medals'] as Map<String, dynamic>;
      for (final (group, actualList) in [
        ('page', pageMedals),
        ('card', cardMedals),
      ]) {
        final specs = medals[group] as List<dynamic>;
        expect(actualList.length, specs.length, reason: group);
        for (var i = 0; i < specs.length; i++) {
          final spec = specs[i] as Map<String, dynamic>;
          final stops = spec['stops'] as List<dynamic>;
          final expectedColors = [
            for (final s in stops)
              _parseColor((s as List<dynamic>)[1] as Map<String, dynamic>),
          ];
          final expectedPos = [
            for (final s in stops) ((s as List<dynamic>)[0] as num).toDouble(),
          ];
          final isDefaultTwoStop =
              expectedPos.length == 2 &&
              expectedPos[0] == 0 &&
              expectedPos[1] == 1;
          expect(
            actualList[i].colors,
            expectedColors,
            reason: '$group[$i].colors',
          );
          expect(
            actualList[i].ink,
            _parseColor(spec['ink'] as Map<String, dynamic>),
            reason: '$group[$i].ink',
          );
          expect(
            actualList[i].stops,
            isDefaultTwoStop ? null : expectedPos,
            reason: '$group[$i].stops',
          );
        }
      }
    });

    test('AppScheme.mint and AppStyle.standard match tokens.json', () {
      final mint =
          (tokens['schemes'] as Map<String, dynamic>)['mint']
              as Map<String, dynamic>;
      expect(AppScheme.mint.id, 'mint');
      expect(AppScheme.mint.label, mint['label']);
      for (final (side, sc) in [
        ('light', AppScheme.mint.light),
        ('dark', AppScheme.mint.dark),
      ]) {
        final spec = mint[side] as Map<String, dynamic>;
        expect(sc.accent, _parseColor(spec['accent'] as Map<String, dynamic>));
        expect(sc.hero, _parseColor(spec['hero'] as Map<String, dynamic>));
        expect(sc.onHero, _parseColor(spec['onHero'] as Map<String, dynamic>));
        expect(
          sc.onHeroMuted,
          _parseColor(spec['onHeroMuted'] as Map<String, dynamic>),
        );
      }

      final std =
          (tokens['styles'] as Map<String, dynamic>)['standard']
              as Map<String, dynamic>;
      expect(AppStyle.standard.id, 'standard');
      expect(AppStyle.standard.label, std['label']);
      expect(AppStyle.standard.density, (std['density'] as num).toDouble());
      final sr = std['radii'] as Map<String, dynamic>;
      expect(AppStyle.standard.shape.check, (sr['check'] as num).toDouble());
      expect(AppStyle.standard.shape.chip, (sr['chip'] as num).toDouble());
      expect(AppStyle.standard.shape.badge, (sr['badge'] as num).toDouble());
      expect(AppStyle.standard.shape.row, (sr['row'] as num).toDouble());
      expect(AppStyle.standard.shape.card, (sr['card'] as num).toDouble());
      expect(AppStyle.standard.shape.hero, (sr['hero'] as num).toDouble());
      expect(AppStyle.standard.shape.nav, (sr['nav'] as num).toDouble());
    });

    test('contrast for faint and outline meets WCAG AA (PR-09)', () {
      final lightFaintBg = _contrastRatio(
        AppPalette.light.faint,
        AppPalette.light.background,
      );
      final lightFaintSurface = _contrastRatio(
        AppPalette.light.faint,
        AppPalette.light.surface,
      );
      final lightOutlineBg = _contrastRatio(
        AppPalette.light.outline,
        AppPalette.light.background,
      );
      final lightOutlineSurface = _contrastRatio(
        AppPalette.light.outline,
        AppPalette.light.surface,
      );
      final darkFaintBg = _contrastRatio(
        AppPalette.dark.faint,
        AppPalette.dark.background,
      );
      final darkFaintSurface = _contrastRatio(
        AppPalette.dark.faint,
        AppPalette.dark.surface,
      );
      final darkOutlineBg = _contrastRatio(
        AppPalette.dark.outline,
        AppPalette.dark.background,
      );
      final darkOutlineSurface = _contrastRatio(
        AppPalette.dark.outline,
        AppPalette.dark.surface,
      );

      expect(lightFaintBg, greaterThanOrEqualTo(4.5));
      expect(lightFaintSurface, greaterThanOrEqualTo(4.5));
      expect(lightOutlineBg, greaterThanOrEqualTo(3.0));
      expect(lightOutlineSurface, greaterThanOrEqualTo(3.0));
      expect(darkFaintBg, greaterThanOrEqualTo(4.5));
      expect(darkFaintSurface, greaterThanOrEqualTo(4.5));
      expect(darkOutlineBg, greaterThanOrEqualTo(3.0));
      expect(darkOutlineSurface, greaterThanOrEqualTo(3.0));
    });
  });
}

import 'dart:io';

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/code_badge.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/shared/widgets/grade_chip.dart';
import 'package:cgpa_calculator/shared/widgets/notice.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/shared/widgets/stat_card.dart';
import 'package:cgpa_calculator/shared/widgets/tag_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _loudType = StyleType(
  family: 'Loud',
  display: TextStyle(fontFamily: 'Loud', fontSize: 31),
  title: TextStyle(fontFamily: 'Loud', fontSize: 31),
  sheetTitle: TextStyle(fontFamily: 'Loud', fontSize: 31),
  editorial: TextStyle(fontFamily: 'Loud', fontSize: 31),
  section: TextStyle(fontFamily: 'Loud', fontSize: 31),
  body: TextStyle(fontFamily: 'Loud', fontSize: 31),
  button: TextStyle(fontFamily: 'Loud', fontSize: 31),
  gradeChip: TextStyle(fontFamily: 'Loud', fontSize: 31),
  label: TextStyle(fontFamily: 'Loud', fontSize: 31),
  caption: TextStyle(fontFamily: 'Loud', fontSize: 31),
);

const _loud = AppStyle(
  id: 'loud',
  label: 'Loud',
  shape: StyleShape(
    check: 5,
    chip: 3,
    badge: 4,
    row: 2,
    card: 1,
    hero: 6,
    nav: 7,
  ),
  text: _loudType,
);

Widget _host(Widget child, AppStyle? style) => MaterialApp(
  key: ValueKey(style?.id),
  theme:
      style == null
          ? AppPalette.light.materialTheme
          : AppPalette.light.materialTheme.copyWith(
            extensions: [AppPalette.light, style],
          ),
  home: Scaffold(body: Center(child: SizedBox(width: 320, child: child))),
);

String? _family(WidgetTester t, Finder of) =>
    t
        .widget<Text>(
          find.descendant(of: of, matching: find.byType(Text)).first,
        )
        .style
        ?.fontFamily;

void main() {
  group('skin', () {
    testWidgets('AppCard default radius follows the style, radius: wins', (
      t,
    ) async {
      double radius() {
        final m = t.widget<Material>(
          find
              .descendant(
                of: find.byType(AppCard),
                matching: find.byType(Material),
              )
              .first,
        );
        final b = (m.shape! as RoundedRectangleBorder).borderRadius;
        return (b as BorderRadius).topLeft.x;
      }

      await t.pumpWidget(_host(const AppCard(child: Text('x')), _loud));
      expect(radius(), 2);
      await t.pumpWidget(_host(const AppCard(child: Text('x')), null));
      expect(radius(), Radii.row);
      await t.pumpWidget(
        _host(const AppCard(radius: 9, child: Text('x')), _loud),
      );
      expect(radius(), 9);
    });

    final text = <String, Widget>{
      'CountBadge': const CountBadge('3'),
      'TagBadge': const TagBadge('yours', tone: TagTone.yours),
      'GradeChip': const GradeChip('B-'),
      'CodeBadge': const CodeBadge('A7', tone: CodeTone.first),
      'Notice': const Notice(text: TextSpan(text: 'careful')),
    };
    text.forEach((name, w) {
      testWidgets('$name takes its text style from the style', (t) async {
        await t.pumpWidget(_host(w, _loud));
        expect(_family(t, find.byWidget(w)), 'Loud');
        await t.pumpWidget(_host(w, null));
        expect(_family(t, find.byWidget(w)), TypeScale.family);
      });
    });

    // Sizes under Standard, recorded before the kit read AppStyle.
    final sizes = <String, (Widget, Size)>{
      'AppCard': (const AppCard(child: Text('x')), Size(320, 46)),
      'CountBadge': (const CountBadge('3'), Size(320, 24)),
      'TagBadge': (const TagBadge('yours', tone: TagTone.yours), Size(320, 22)),
      'GradeChip': (const GradeChip('B-'), Size(320, 600)),
      'CodeBadge': (const CodeBadge('A7', tone: CodeTone.first), Size(320, 29)),
      'Notice': (const Notice(text: TextSpan(text: 'careful')), Size(320, 33)),
      'StatCard': (
        const StatCard(label: 'SGPA', value: '8.40', caption: 'of 10'),
        Size(320, 104),
      ),
      'PageHeader': (
        const PageHeader(eyebrow: 'EYEBROW', title: 'Title'),
        Size(320, 600),
      ),
    };
    sizes.forEach((name, e) {
      testWidgets('Standard is untouched: $name', (t) async {
        await t.pumpWidget(_host(e.$1, null));
        expect(t.getSize(find.byWidget(e.$1)), e.$2);
      });
    });

    testWidgets('StatCard, PageHeader and ConfirmDialog render under loud', (
      t,
    ) async {
      for (final w in <Widget>[
        const StatCard(label: 'SGPA', value: '8.40', caption: 'of 10'),
        const PageHeader(eyebrow: 'EYEBROW', title: 'Title'),
        const ConfirmDialog(title: 'Sure?', body: 'Body', action: 'Do it'),
      ]) {
        await t.pumpWidget(_host(w, _loud));
        expect(t.takeException(), isNull);
      }
    });

    test('the kit has no Radii or TypeScale left, bar marked lines', () {
      final left = <String>[];
      final na = <String>[];
      for (final f in Directory('lib/shared/widgets').listSync()) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!RegExp(r'\b(Radii|TypeScale)\.').hasMatch(lines[i])) continue;
          if (i > 0 && lines[i - 1].contains('// skin: n/a (')) {
            na.add('${f.path}:${i + 1}');
          } else if (lines[i].contains('// skin: n/a (')) {
            na.add('${f.path}:${i + 1}');
          } else {
            left.add('${f.path}:${i + 1}');
          }
        }
      }
      // ignore: avoid_print
      print('skin: n/a lines: $na');
      expect(left, isEmpty);
    });
  });
}

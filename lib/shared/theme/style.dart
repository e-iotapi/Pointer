import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/theme/tokens.g.dart';
import 'package:flutter/material.dart';

/// Corner radii of a style.
@immutable
class StyleShape {
  const StyleShape({
    required this.check,
    required this.chip,
    required this.badge,
    required this.row,
    required this.card,
    required this.hero,
    required this.nav,
  });
  final double check, chip, badge, row, card, hero, nav;
}

/// Text styles of a style. Colourless, like [TypeScale].
@immutable
class StyleType {
  const StyleType({
    required this.family,
    required this.display,
    required this.title,
    required this.sheetTitle,
    required this.editorial,
    required this.section,
    required this.body,
    required this.button,
    required this.gradeChip,
    required this.label,
    required this.caption,
  });
  final String family;
  final TextStyle display,
      title,
      sheetTitle,
      editorial,
      section,
      body,
      button,
      gradeChip,
      label,
      caption;
}

/// A style: shape, type and density. Holds no colour (that is `AppScheme`).
/// Only `lib/shared/**` reads it; feature code asks the kit.
@immutable
class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle({
    required this.id,
    required this.label,
    required this.shape,
    required this.text,
    this.density = 1,
  });
  final String id, label;
  final StyleShape shape;

  /// Named `text`, not `type`: [ThemeExtension.type] is the lookup key.
  final StyleType text;

  /// Multiplies Space gaps for a style that is roomier or tighter. 1 = Standard.
  final double density;
  double space(double v) => v * density;

  /// Today's look: every value is the matching constant in tokens.dart.
  static const standard = AppStyle(
    id: GeneratedStyles.standardId,
    label: GeneratedStyles.standardLabel,
    density: GeneratedStyles.standardDensity,
    shape: StyleShape(
      check: GeneratedStyles.standardRadiusCheck,
      chip: GeneratedStyles.standardRadiusChip,
      badge: GeneratedStyles.standardRadiusBadge,
      row: GeneratedStyles.standardRadiusRow,
      card: GeneratedStyles.standardRadiusCard,
      hero: GeneratedStyles.standardRadiusHero,
      nav: GeneratedStyles.standardRadiusNav,
    ),
    text: StyleType(
      family: TypeScale.family,
      display: TypeScale.display,
      title: TypeScale.title,
      sheetTitle: TypeScale.sheetTitle,
      editorial: TypeScale.editorial,
      section: TypeScale.section,
      body: TypeScale.body,
      button: TypeScale.button,
      gradeChip: TypeScale.gradeChip,
      label: TypeScale.label,
      caption: TypeScale.caption,
    ),
  );
  static const all = <AppStyle>[standard];

  /// The style of the theme at [c], or [standard] without one.
  static AppStyle of(BuildContext c) =>
      Theme.of(c).extension<AppStyle>() ?? standard;

  // A style switch is not animated.
  @override
  AppStyle copyWith() => this;

  @override
  AppStyle lerp(AppStyle? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

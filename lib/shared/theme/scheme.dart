import 'package:cgpa_calculator/shared/theme/tokens.g.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The accent family of a palette: what a colour scheme changes. Everything
/// else in AppPalette is neutral and shared by every scheme.
@immutable
class SchemeColors {
  const SchemeColors({
    required this.accent,
    required this.hero,
    required this.onHero,
    required this.onHeroMuted,
  });
  final Color accent, hero, onHero, onHeroMuted;
}

/// A colour scheme: the accent family in light and in dark. Independent of
/// `AppStyle` (shape and type).
@immutable
class AppScheme {
  const AppScheme({
    required this.id,
    required this.label,
    required this.light,
    required this.dark,
  });
  final String id, label;
  final SchemeColors light, dark;
  SchemeColors of(bool isDark) => isDark ? dark : light;

  /// Today's colours.
  static const mint = AppScheme(
    id: GeneratedSchemes.mintId,
    label: GeneratedSchemes.mintLabel,
    light: SchemeColors(
      accent: GeneratedSchemes.mintLightAccent,
      hero: GeneratedSchemes.mintLightHero,
      onHero: GeneratedSchemes.mintLightOnHero,
      onHeroMuted: GeneratedSchemes.mintLightOnHeroMuted,
    ),
    dark: SchemeColors(
      accent: GeneratedSchemes.mintDarkAccent,
      hero: GeneratedSchemes.mintDarkHero,
      onHero: GeneratedSchemes.mintDarkOnHero,
      onHeroMuted: GeneratedSchemes.mintDarkOnHeroMuted,
    ),
  );
  static const all = <AppScheme>[mint];
  static AppScheme byId(String id) =>
      all.firstWhere((s) => s.id == id, orElse: () => mint);
}

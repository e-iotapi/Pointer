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
    id: 'mint',
    label: 'Mint',
    light: SchemeColors(
      accent: Color(0xFF1F5C4D),
      hero: Color(0xFFB4DED0),
      onHero: Color(0xFF17170F),
      onHeroMuted: Color(0xFF24564A),
    ),
    dark: SchemeColors(
      accent: Color(0xFFCDE8C8),
      hero: Color(0xFFCDE8C8),
      onHero: Color(0xFF14210F),
      onHeroMuted: Color(0xFF14210F),
    ),
  );
  static const all = <AppScheme>[mint];
  static AppScheme byId(String id) =>
      all.firstWhere((s) => s.id == id, orElse: () => mint);
}

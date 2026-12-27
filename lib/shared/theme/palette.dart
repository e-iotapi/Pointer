import 'package:cgpa_calculator/shared/theme/circle_reveal.dart';
import 'package:cgpa_calculator/shared/theme/scheme.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/theme/tokens.g.dart';
import 'package:flutter/material.dart';

/// Fill and text colour for one grade chip.
@immutable
class GradeTone {
  const GradeTone(this.fill, this.text);

  /// The chip's background.
  final Color fill;

  /// The chip's label colour.
  final Color text;
}

/// Every colour the app paints with, by role.
///
/// Reaches widgets as a [ThemeExtension], so new code reads it with
/// [AppPalette.of]. Code above the app's Theme (the sign-in snackbar, the
/// system bars) reads the global `thm` by the same role names.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.name,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.text,
    required this.textMuted,
    required this.divider,
    required this.border,
    required this.outline,
    required this.accent,
    required this.icon,
    required this.inverse,
    required this.onInverse,
    required this.hero,
    required this.onHero,
    required this.onHeroMuted,
    required this.navBackground,
    required this.navIcon,
    required this.ahead,
    required this.behind,
  });

  /// The theme's name, `light` or `dark`.
  final String name;

  /// Page ground.
  final Color background;

  /// Cards and course rows.
  final Color surface;

  /// Buttons and inputs lifted off the ground.
  final Color surfaceRaised;

  /// Wells set into a surface, e.g. the credits badge on a course row.
  final Color surfaceSunken;

  /// Primary text.
  final Color text;

  /// Secondary text.
  final Color textMuted;

  /// Separator lines between rows.
  final Color divider;

  /// Strong border, usually drawn at low alpha.
  final Color border;

  /// Hairline outline of unselected pills and buttons.
  final Color outline;

  /// Highlight for text and icons that need to stand out.
  final Color accent;

  /// Default icon colour.
  final Color icon;

  /// The high-contrast fill of a selected pill, and its label.
  final Color inverse;

  /// Text and icons on [inverse].
  final Color onInverse;

  /// The one accent-filled card per screen (SGPA, offshoot total).
  final Color hero;

  /// Text and icons on [hero].
  final Color onHero;

  /// Secondary text on [hero].
  final Color onHeroMuted;

  /// The bottom navigation bar's background.
  final Color navBackground;

  /// The bottom navigation bar's icon colour.
  final Color navIcon;

  /// Class-average delta. Green/orange rather than green/red so colour-blind
  /// readers can separate them — and the arrow and word carry it regardless.
  final Color ahead;

  /// Class-average delta when below the average; see [ahead].
  final Color behind;

  /// Whether the palette is dark.
  bool get isDark =>
      ThemeData.estimateBrightnessForColor(background) == Brightness.dark;

  /// The chip colours for [grade], or the blank grade's when unknown.
  GradeTone gradeTone(String grade) {
    final tones = isDark ? _darkTones : _lightTones;
    return tones[grade] ?? tones['']!;
  }

  /// Amber: something the student should look at — a value they made theirs,
  /// an official change waiting, a reported link.
  GradeTone get noticeTone =>
      isDark
          ? const GradeTone(
            GeneratedPaletteDark.noticeToneFill,
            GeneratedPaletteDark.noticeToneText,
          )
          : const GradeTone(
            GeneratedPaletteLight.noticeToneFill,
            GeneratedPaletteLight.noticeToneText,
          );

  /// A link waiting for approval (Your links board): amber, a little deeper
  /// in dark than [noticeTone].
  GradeTone get waitingTone =>
      isDark
          ? const GradeTone(
            GeneratedPaletteDark.waitingToneFill,
            GeneratedPaletteDark.waitingToneText,
          )
          : const GradeTone(
            GeneratedPaletteLight.waitingToneFill,
            GeneratedPaletteLight.waitingToneText,
          );

  /// A rejected link, and the reason beside it.
  GradeTone get rejectedTone =>
      isDark
          ? const GradeTone(
            GeneratedPaletteDark.rejectedToneFill,
            GeneratedPaletteDark.rejectedToneText,
          )
          : const GradeTone(
            GeneratedPaletteLight.rejectedToneFill,
            GeneratedPaletteLight.rejectedToneText,
          );

  /// Fill of a small tag chip (a branch beside a name).
  Color get chipFill => isDark ? surfaceSunken : GeneratedPaletteLight.chipFill;

  /// Tone for a course that exists but does not count (e.g. a dropped
  /// offshoot course).
  GradeTone get mutedTone => (isDark ? _darkTones : _lightTones)['']!;

  /// The Calendar's NOW line and its label (boards FlS_CalendarWeek).
  Color get nowLine =>
      isDark ? GeneratedPaletteDark.nowLine : GeneratedPaletteLight.nowLine;

  /// Hour labels on the week grid, fainter than [textMuted].
  Color get faint =>
      isDark ? GeneratedPaletteDark.faint : GeneratedPaletteLight.faint;

  /// A destructive action's ink, and the wash behind its icon.
  Color get danger =>
      isDark ? GeneratedPaletteDark.danger : GeneratedPaletteLight.danger;
  Color get dangerSoft =>
      isDark
          ? GeneratedPaletteDark.dangerSoft
          : GeneratedPaletteLight.dangerSoft;

  /// A bottom sheet's or a small dialog's fill (boards PfCalSheet and
  /// PfCalSheetDark) and the round close button on it.
  Color get sheetFill =>
      isDark ? GeneratedPaletteDark.sheetFill : GeneratedPaletteLight.sheetFill;
  Color get closeFill =>
      isDark ? surfaceSunken : GeneratedPaletteLight.closeFill;

  /// What dims the page behind a sheet or dialog.
  Color get scrim =>
      isDark ? GeneratedPaletteDark.scrim : GeneratedPaletteLight.scrim;

  static final _themes = <String, ThemeData>{};

  /// Cached per palette [name] (the palettes are `const` singletons):
  /// docs/topics/05_ui_and_routing.md, so a theme switch never rebuilds `ColorScheme.fromSeed`.
  ThemeData get materialTheme => _themes[name] ??= _buildTheme();

  ThemeData _buildTheme() {
    final b = isDark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: b,
    ).copyWith(
      primary: inverse,
      onPrimary: onInverse,
      secondary: accent,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: textMuted,
      outline: outline,
      outlineVariant: divider,
      error: behind,
    );
    final base = ThemeData(
      brightness: b,
      colorScheme: scheme,
      fontFamily: TypeScale.family,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final p in TargetPlatform.values)
            p: const CircleRevealTransitionsBuilder(),
        },
      ),
    );
    TextStyle btn(Color c) =>
        TypeScale.button.copyWith(fontWeight: FontWeight.w700, color: c);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      textTheme: base.textTheme.apply(
        fontFamily: TypeScale.family,
        bodyColor: text,
        displayColor: text,
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamily: TypeScale.family,
      ),
      iconTheme: IconThemeData(color: icon),
      dividerColor: divider,
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: btn(accent),
          minimumSize: const Size(Sizes.minTouch, Sizes.minTouch),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: inverse,
          foregroundColor: onInverse,
          textStyle: btn(onInverse),
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: BorderSide(color: text, width: 1.5),
          textStyle: btn(text),
          shape: const StadiumBorder(),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? hero : surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? inverse : divider,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? inverse : null,
        ),
        checkColor: WidgetStatePropertyAll(onInverse),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.row),
        ),
        titleTextStyle: TypeScale.section.copyWith(color: text),
        contentTextStyle: TypeScale.body.copyWith(
          color: textMuted,
          fontWeight: FontWeight.w500,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: background,
        dragHandleColor: outline,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: inverse,
        behavior: SnackBarBehavior.floating,
        contentTextStyle: TypeScale.body.copyWith(color: onInverse),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: surface,
        headerForegroundColor: text,
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TypeScale.body.copyWith(
          color: textMuted,
          fontWeight: FontWeight.w500,
        ),
        labelStyle: TypeScale.body.copyWith(color: textMuted),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: text),
      extensions: [this, AppStyle.standard],
      pageTransitionsTheme: base.pageTransitionsTheme,
    );
  }

  /// The palette of the theme at [context], or [light] without one.
  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? light;

  /// This palette under another name.
  AppPalette renamed(String newName) => AppPalette(
    name: newName,
    background: background,
    surface: surface,
    surfaceRaised: surfaceRaised,
    surfaceSunken: surfaceSunken,
    text: text,
    textMuted: textMuted,
    divider: divider,
    border: border,
    outline: outline,
    accent: accent,
    icon: icon,
    inverse: inverse,
    onInverse: onInverse,
    hero: hero,
    onHero: onHero,
    onHeroMuted: onHeroMuted,
    navBackground: navBackground,
    navIcon: navIcon,
    ahead: ahead,
    behind: behind,
  );

  /// This palette in colour scheme [s]: only the accent family changes.
  /// Mint is today's colours, so it returns this same instance.
  AppPalette withScheme(AppScheme s) {
    if (s == AppScheme.mint) return this;
    final c = s.of(isDark);
    return AppPalette(
      name: '$name-${s.id}',
      background: background,
      surface: surface,
      surfaceRaised: surfaceRaised,
      surfaceSunken: surfaceSunken,
      text: text,
      textMuted: textMuted,
      divider: divider,
      border: border,
      outline: outline,
      accent: c.accent,
      icon: icon,
      inverse: inverse,
      onInverse: onInverse,
      hero: c.hero,
      onHero: c.onHero,
      onHeroMuted: c.onHeroMuted,
      navBackground: navBackground,
      navIcon: navIcon,
      ahead: ahead,
      behind: behind,
    );
  }

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) =>
      other == null || t < 0.5 ? this : other;

  /// Legacy name of [name], still read by the remaining legacy screens.
  String get theme => name;

  /// The redesign's light mode.
  static const light = AppPalette(
    name: 'Light',
    background: GeneratedPaletteLight.background,
    surface: GeneratedPaletteLight.surface,
    surfaceRaised: GeneratedPaletteLight.surfaceRaised,
    surfaceSunken: GeneratedPaletteLight.surfaceSunken,
    text: GeneratedPaletteLight.text,
    textMuted: GeneratedPaletteLight.textMuted,
    divider: GeneratedPaletteLight.divider,
    border: GeneratedPaletteLight.border,
    outline: GeneratedPaletteLight.outline,
    accent: GeneratedPaletteLight.accent,
    icon: GeneratedPaletteLight.icon,
    inverse: GeneratedPaletteLight.inverse,
    onInverse: GeneratedPaletteLight.onInverse,
    hero: GeneratedPaletteLight.hero,
    onHero: GeneratedPaletteLight.onHero,
    onHeroMuted: GeneratedPaletteLight.onHeroMuted,
    navBackground: GeneratedPaletteLight.navBackground,
    navIcon: GeneratedPaletteLight.navIcon,
    ahead: GeneratedPaletteLight.ahead,
    behind: GeneratedPaletteLight.behind,
  );

  /// The redesign's dark mode.
  static const dark = AppPalette(
    name: 'Dark',
    background: GeneratedPaletteDark.background,
    surface: GeneratedPaletteDark.surface,
    surfaceRaised: GeneratedPaletteDark.surfaceRaised,
    surfaceSunken: GeneratedPaletteDark.surfaceSunken,
    text: GeneratedPaletteDark.text,
    textMuted: GeneratedPaletteDark.textMuted,
    divider: GeneratedPaletteDark.divider,
    border: GeneratedPaletteDark.border,
    outline: GeneratedPaletteDark.outline,
    accent: GeneratedPaletteDark.accent,
    icon: GeneratedPaletteDark.icon,
    inverse: GeneratedPaletteDark.inverse,
    onInverse: GeneratedPaletteDark.onInverse,
    hero: GeneratedPaletteDark.hero,
    onHero: GeneratedPaletteDark.onHero,
    onHeroMuted: GeneratedPaletteDark.onHeroMuted,
    navBackground: GeneratedPaletteDark.navBackground,
    navIcon: GeneratedPaletteDark.navIcon,
    ahead: GeneratedPaletteDark.ahead,
    behind: GeneratedPaletteDark.behind,
  );

  /// The two user-selectable themes. The names are what `selected_theme`
  /// has always stored for light and dark.
  static final List<AppPalette> named = [
    light.renamed('White'),
    dark.renamed('Black'),
  ];

  /// The palette saved as [saved], after [resolveName].
  static AppPalette byName(String saved) =>
      named.firstWhere((p) => p.name == resolveName(saved));

  /// Maps a saved theme name onto one that still exists. The six colour
  /// themes were removed; each falls back to the mode it resembled.
  static String resolveName(String saved) => switch (saved) {
    'White' || 'Black' => saved,
    'Blue' || 'Coffee' || 'Emerald' || 'Cyberpunk' => 'Black',
    _ => 'White',
  };
}

// A, A-, B, B- and the muted tone are taken from the design boards. C and
// below extend the same scheme: amber for C, the "behind" orange for D and
// under, and neutral for anything that is not a letter grade.
const _lightTones = {
  'A': GradeTone(
    GeneratedGradeTones.lightAFill,
    GeneratedGradeTones.lightAText,
  ),
  'A-': GradeTone(
    GeneratedGradeTones.lightAMinusFill,
    GeneratedGradeTones.lightAMinusText,
  ),
  'B': GradeTone(
    GeneratedGradeTones.lightBFill,
    GeneratedGradeTones.lightBText,
  ),
  'B-': GradeTone(
    GeneratedGradeTones.lightBMinusFill,
    GeneratedGradeTones.lightBMinusText,
  ),
  'C': GradeTone(
    GeneratedGradeTones.lightCFill,
    GeneratedGradeTones.lightCText,
  ),
  'C-': GradeTone(
    GeneratedGradeTones.lightCMinusFill,
    GeneratedGradeTones.lightCMinusText,
  ),
  'D': GradeTone(
    GeneratedGradeTones.lightDFill,
    GeneratedGradeTones.lightDText,
  ),
  'E': GradeTone(
    GeneratedGradeTones.lightEFill,
    GeneratedGradeTones.lightEText,
  ),
  'NC': GradeTone(
    GeneratedGradeTones.lightNcFill,
    GeneratedGradeTones.lightNcText,
  ),
  '': GradeTone(
    GeneratedGradeTones.lightBlankFill,
    GeneratedGradeTones.lightBlankText,
  ),
};

const _darkTones = {
  'A': GradeTone(GeneratedGradeTones.darkAFill, GeneratedGradeTones.darkAText),
  'A-': GradeTone(
    GeneratedGradeTones.darkAMinusFill,
    GeneratedGradeTones.darkAMinusText,
  ),
  'B': GradeTone(GeneratedGradeTones.darkBFill, GeneratedGradeTones.darkBText),
  'B-': GradeTone(
    GeneratedGradeTones.darkBMinusFill,
    GeneratedGradeTones.darkBMinusText,
  ),
  'C': GradeTone(GeneratedGradeTones.darkCFill, GeneratedGradeTones.darkCText),
  'C-': GradeTone(
    GeneratedGradeTones.darkCMinusFill,
    GeneratedGradeTones.darkCMinusText,
  ),
  'D': GradeTone(GeneratedGradeTones.darkDFill, GeneratedGradeTones.darkDText),
  'E': GradeTone(GeneratedGradeTones.darkEFill, GeneratedGradeTones.darkEText),
  'NC': GradeTone(
    GeneratedGradeTones.darkNcFill,
    GeneratedGradeTones.darkNcText,
  ),
  // Matches AppPalette.dark.surfaceSunken/textMuted (BUG-27): the old fill
  // was a hair off surface (0xFF1C1C1A), so GD/W/"–" badges were invisible.
  '': GradeTone(
    GeneratedGradeTones.darkBlankFill,
    GeneratedGradeTones.darkBlankText,
  ),
};

/// One leaderboard medal: a 135-degree gradient and the ink on it. The
/// boards draw it the same in light and dark.
@immutable
class Medal {
  const Medal(this.colors, this.ink, [this.stops]);
  final List<Color> colors;
  final Color ink;
  final List<double>? stops;
}

/// Places 1 to 5 on the leaderboard page (board PfLeaderboard).
const pageMedals = [
  Medal(
    GeneratedMedals.page1Colors,
    GeneratedMedals.page1Ink,
    GeneratedMedals.page1Stops,
  ),
  Medal(
    GeneratedMedals.page2Colors,
    GeneratedMedals.page2Ink,
    GeneratedMedals.page2Stops,
  ),
  Medal(
    GeneratedMedals.page3Colors,
    GeneratedMedals.page3Ink,
    GeneratedMedals.page3Stops,
  ),
  Medal(
    GeneratedMedals.page4Colors,
    GeneratedMedals.page4Ink,
    GeneratedMedals.page4Stops,
  ),
  Medal(
    GeneratedMedals.page5Colors,
    GeneratedMedals.page5Ink,
    GeneratedMedals.page5Stops,
  ),
];

/// Places 1 to 5 on More's leaderboard card (board FlS_More).
const cardMedals = [
  Medal(
    GeneratedMedals.card1Colors,
    GeneratedMedals.card1Ink,
    GeneratedMedals.card1Stops,
  ),
  Medal(
    GeneratedMedals.card2Colors,
    GeneratedMedals.card2Ink,
    GeneratedMedals.card2Stops,
  ),
  Medal(
    GeneratedMedals.card3Colors,
    GeneratedMedals.card3Ink,
    GeneratedMedals.card3Stops,
  ),
  Medal(
    GeneratedMedals.card4Colors,
    GeneratedMedals.card4Ink,
    GeneratedMedals.card4Stops,
  ),
  Medal(
    GeneratedMedals.card5Colors,
    GeneratedMedals.card5Ink,
    GeneratedMedals.card5Stops,
  ),
];

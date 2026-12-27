import 'package:cgpa_calculator/shared/theme/tokens.g.dart';
import 'package:flutter/widgets.dart';

/// Spacing scale. Every gap and padding in new code comes from here.
abstract final class Space {
  static const double xxs = GeneratedSpace.xxs;
  static const double xs = GeneratedSpace.xs;
  static const double sm = GeneratedSpace.sm;
  static const double md = GeneratedSpace.md;
  static const double lg = GeneratedSpace.lg;
  static const double xl = GeneratedSpace.xl;
  static const double xxl = GeneratedSpace.xxl;
  static const double xxxl = GeneratedSpace.xxxl;

  /// Side padding of a phone-width page.
  static const double gutter = GeneratedSpace.gutter;
}

/// Corner radii, smallest to largest.
abstract final class Radii {
  static const double check = GeneratedRadii.check;
  static const double chip = GeneratedRadii.chip;
  static const double badge = GeneratedRadii.badge;
  static const double row = GeneratedRadii.row;
  static const double card = GeneratedRadii.card;
  static const double hero = GeneratedRadii.hero;
  static const double nav = GeneratedRadii.nav;
}

/// Fixed control sizes. Heights are fixed, never a fraction of the screen.
abstract final class Sizes {
  static const double minTouch = GeneratedSizes.minTouch;
  static const double iconButton = GeneratedSizes.iconButton;
  static const double pill = GeneratedSizes.pill;
  static const double pillSmall = GeneratedSizes.pillSmall;
  static const double gradeChipHeight = GeneratedSizes.gradeChipHeight;
  static const double gradeChipMinWidth = GeneratedSizes.gradeChipMinWidth;
  static const double creditBadge = GeneratedSizes.creditBadge;
  static const double nav = GeneratedSizes.nav;
  static const double navItem = GeneratedSizes.navItem;
}

/// Animation durations.
abstract final class Motion {
  /// For taps and small state changes.
  static const fast = Duration(milliseconds: 120);

  /// The default.
  static const base = Duration(milliseconds: 220);

  /// For larger movements.
  static const slow = Duration(milliseconds: 380);

  /// The standard curve for anything entering or moving.
  static const curve = Curves.easeOutCubic;

  /// For anything leaving.
  static const exitCurve = Curves.easeInCubic;
}

/// Type scale. Colourless: callers add colour from the palette with
/// `copyWith(color: …)`.
abstract final class TypeScale {
  /// The bundled font family.
  static const family = GeneratedTypeScale.family;

  /// Large numbers on stat cards.
  static const display = GeneratedTypeScale.display;

  /// Screen title, e.g. the user's name under the greeting.
  static const title = GeneratedTypeScale.title;

  /// A bottom sheet's title ("Add a course").
  static const sheetTitle = GeneratedTypeScale.sheetTitle;

  /// The sentence-style summary line under the title.
  static const editorial = GeneratedTypeScale.editorial;

  static const section = GeneratedTypeScale.section;

  static const body = GeneratedTypeScale.body;

  static const button = GeneratedTypeScale.button;

  static const gradeChip = GeneratedTypeScale.gradeChip;

  /// Upper-case card labels ("SGPA").
  static const label = GeneratedTypeScale.label;

  static const caption = GeneratedTypeScale.caption;
}

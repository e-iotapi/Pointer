import 'package:cgpa_calculator/app/deferred.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

export 'package:cgpa_calculator/app/deferred.dart' show DeferredLib;

bool _always() => true;

/// A card on the More hub. The hub wraps [builder]'s widget in the tour key
/// [tourId] (when set) and shows it only while [visible] is true, redrawing
/// when [rebuildOn] notifies.
class MoreEntry {
  const MoreEntry({
    required this.id,
    required this.order,
    required this.builder,
    this.tourId,
    this.visible = _always,
    this.rebuildOn,
  });
  final String id;

  /// Lower first; ties keep the module order of `features.dart`.
  final int order;
  final String? tourId;
  final Widget Function(BuildContext) builder;
  final bool Function() visible;
  final Listenable? rebuildOn;
}

/// A header button on Home, drawn at `size` and wrapped in the tour key
/// [tourId] (when set) by the Home header.
class HomeEntry {
  const HomeEntry({
    required this.id,
    required this.order,
    required this.builder,
    this.tourId,
  });
  final String id;
  final int order;
  final String? tourId;
  final Widget Function(BuildContext, double size) builder;
}

/// The sections of the Settings screen, in the order it draws them.
enum SettingsSection { roles, academics, appearance, profiles, app, data }

/// A row a feature owns in Settings.
class SettingsEntry {
  const SettingsEntry({
    required this.id,
    required this.order,
    required this.section,
    required this.builder,
    this.visible = _always,
  });
  final String id;
  final int order;
  final SettingsSection section;
  final Widget Function(BuildContext) builder;

  /// The row is drawn only while this is true.
  final bool Function() visible;
}

/// What a feature adds to the app. Declared in `<feature>/<feature>_module.dart`
/// and listed once in `features.dart`.
class FeatureModule {
  const FeatureModule({
    required this.id,
    this.routes = const [],
    this.moreRoutes = const [],
    this.moreEntries = const [],
    this.homeEntries = const [],
    this.settingsEntries = const [],
    this.bare = const {},
    this.dataJobs,
    this.calendarSources = const [],
    this.lib,
  });
  final String id;

  /// Mounted under Home, after the routes `router.dart` still lists.
  final List<RouteBase> routes;

  /// Mounted under Home's `more` route (the pages the hub opens).
  final List<RouteBase> moreRoutes;
  final List<MoreEntry> moreEntries;
  final List<HomeEntry> homeEntries;
  final List<SettingsEntry> settingsEntries;

  /// Route pattern to the page widget tests show when no router is above.
  final Map<String, BarePage> bare;

  /// The shared data this feature warms after the first frame, built when the
  /// run starts (`prefetch_levels.dart` gathers every module's).
  final List<DataJob> Function(DataCtx)? dataJobs;

  /// Feeds the calendar (see `lib/core/calendar/source.dart`).
  final List<CalendarSource Function()> calendarSources;

  /// The deferred library behind this module's screens, when it has one; the
  /// tier loader (`lib/app/tier_loader.dart`) loads it by the module's tier.
  final DeferredLib? lib;
}

import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/core/calendar/source.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/features/more/more_page.dart';
import 'package:cgpa_calculator/features/settings/settings_page.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';

List<T> _sorted<T>(
  List<FeatureModule> mods,
  List<T> Function(FeatureModule) pick,
  int Function(T) order,
) {
  // List.sort is not stable, so the module position breaks ties.
  final all = [for (final m in mods) ...pick(m)];
  final pos = {for (var i = 0; i < all.length; i++) all[i]: i};
  return all..sort((a, b) {
    final c = order(a).compareTo(order(b));
    return c != 0 ? c : pos[a]!.compareTo(pos[b]!);
  });
}

/// The More cards of [mods], lowest `order` first.
List<MoreEntry> moreEntries([List<FeatureModule>? mods]) =>
    _sorted(mods ?? modules, (m) => m.moreEntries, (e) => e.order);

/// The calendar sources of [mods], one registry for the Calendar page.
CalendarRegistry calendarSourcesOf([List<FeatureModule>? mods]) =>
    CalendarRegistry([
      for (final m in mods ?? modules)
        for (final f in m.calendarSources) f(),
    ]);

/// The Home entries of [mods], lowest `order` first.
List<HomeEntry> homeEntries([List<FeatureModule>? mods]) =>
    _sorted(mods ?? modules, (m) => m.homeEntries, (e) => e.order);

/// The Settings rows of [mods]: by section, then `order`.
List<SettingsEntry> settingsEntries([List<FeatureModule>? mods]) => _sorted(
  mods ?? modules,
  (m) => m.settingsEntries,
  (e) => e.section.index * 1000 + e.order,
);

/// Wires the pages that must not import the registry (a cycle) and registers
/// every module's `bare` pages for screens pumped without a router (widget
/// tests; `main.dart` calls it too). Replaces `registerBarePages`.
void registerModules() {
  bareNotFound = () => const NotFoundPage();
  settingsEntriesOf = settingsEntries;
  moreEntriesOf = moreEntries;
  for (final m in modules) {
    m.bare.forEach(registerBarePage);
  }
}


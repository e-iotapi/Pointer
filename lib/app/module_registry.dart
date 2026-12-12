import 'package:cgpa_calculator/app/features.dart';
import 'package:cgpa_calculator/app/module.dart';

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
List<MoreEntry> moreEntries([List<FeatureModule> mods = modules]) =>
    _sorted(mods, (m) => m.moreEntries, (e) => e.order);

/// The Home entries of [mods], lowest `order` first.
List<HomeEntry> homeEntries([List<FeatureModule> mods = modules]) =>
    _sorted(mods, (m) => m.homeEntries, (e) => e.order);

/// The Settings rows of [mods]: by section, then `order`.
List<SettingsEntry> settingsEntries([List<FeatureModule> mods = modules]) =>
    _sorted(
      mods,
      (m) => m.settingsEntries,
      (e) => e.section.index * 1000 + e.order,
    );

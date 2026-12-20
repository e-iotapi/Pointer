import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:hive_ce/hive.dart';

const _recentKey = 'openAsRecent';

/// What Open as opened last on this device, most recent first.
List<String> openedRecently() {
  if (!Hive.isBoxOpen(deviceBoxName)) return const [];
  final raw = Hive.box(deviceBoxName).get(_recentKey);
  return raw is List ? [for (final r in raw) '$r'] : const [];
}

/// Puts [key] first in the remembered list (eight at most).
Future<void> rememberOpenAs(String key) async {
  if (!Hive.isBoxOpen(deviceBoxName)) return;
  final next = [key, ...openedRecently().where((k) => k != key)].take(8);
  await Hive.box(deviceBoxName).put(_recentKey, next.toList());
}

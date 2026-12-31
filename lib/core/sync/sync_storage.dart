import 'package:cgpa_calculator/course.dart';
import 'package:hive_ce/hive.dart';

/// The Hive boxes behind Sync (lib/sync.dart): which ones are mirrored into
/// `users/{uid}`, how they open, and how a server copy replaces one. No
/// Firestore, no rev or conflict logic.

/// The boxes mirrored into users/{uid}. Caches of shared data never
/// belong here (core/storage/cache_boxes.dart).
const syncBoxNames = ['settingsBox', 'coursesBox', 'offshootBox', 'marksBox'];

/// An open synced box, under the value type it was opened with.
Box syncBox(String n) =>
    n == 'settingsBox' || n == 'marksBox' ? Hive.box(n) : Hive.box<Course>(n);

/// Opens the sync metadata box and every synced box; returns the metadata box.
Future<Box> openSyncBoxes() async {
  final boxes = await Future.wait<Box>([
    Hive.openBox('syncMeta'),
    Hive.openBox('settingsBox'),
    Hive.openBox<Course>('coursesBox'),
    Hive.openBox<Course>('offshootBox'),
    Hive.openBox('marksBox'),
  ]);
  return boxes[0];
}

/// Whether this device's [snapshot] differs from the last one the account got.
/// Works before sync has started, where Sync.hasUnsynced cannot tell; a copy
/// that cannot be read counts as unsaved.
bool hasUnsyncedCopy(String Function() snapshot) {
  try {
    return snapshot() != Hive.box('syncMeta').get('last');
  } on Object {
    return true;
  }
}

/// Deletes the synced boxes and the sync metadata from disk, for a device whose
/// boxes do not open.
Future<void> deleteSyncBoxes() async {
  for (final n in [...syncBoxNames, 'syncMeta']) {
    await Hive.deleteBoxFromDisk(n);
  }
}

/// Replaces everything in one synced box with [rows] (already decoded).
Future<void> replaceSyncBox(String n, Map<dynamic, dynamic> rows) async {
  final box = syncBox(n);
  await box.clear();
  if (box is Box<Course>) {
    await box.putAll(rows.cast<dynamic, Course>());
  } else {
    await box.putAll(rows);
  }
}

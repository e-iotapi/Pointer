import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:hive_ce/hive.dart';

const _previewKey = 'previewCampus';
const _campuses = ['goa', 'hyderabad', 'pilani'];

/// The campus More's pages show: an owner's or admin's pick on this device
/// (Settings › Campus), else the address's own, else the pick. View only:
/// never written to the profile or Firestore (BUG-16).
String? viewCampus() {
  final raw =
      Hive.isBoxOpen(deviceBoxName)
          ? Hive.box(deviceBoxName).get(_previewKey)
          : null;
  final pick = _campuses.contains(raw) ? raw as String : null;
  if (pick != null && myRoles.value.reachesAdmin) return pick;
  return campusOfAddress(roleStore?.me ?? '') ?? pick;
}

/// Saves [campus] as this device's preview pick; a closed box saves nothing.
Future<void> setViewCampus(String campus) async {
  if (Hive.isBoxOpen(deviceBoxName)) {
    await Hive.box(deviceBoxName).put(_previewKey, campus);
  }
}

import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/core/prefs/prefs_store.dart';
import 'package:cgpa_calculator/shared/settings_item.dart';
import 'package:flutter/material.dart';

/// The Settings "Show Offshoot tab" switch.
Widget offshootSwitchRow({
  required bool show,
  required ValueChanged<bool> onChanged,
}) => SettingsSwitchItem(
  icon: Icons.visibility_outlined,
  label: 'Show Offshoot tab',
  subtitle: 'On by default. Off puts More in its place.',
  value: show,
  onChanged: onChanged,
);

/// Tap only; the store writes the device copy first, so a failed sync leaves
/// the switch where the person put it.
Future<void> _setShow(bool show) async {
  try {
    await prefsStore!.setOffshootHidden(!show);
  } catch (e) {
    debugPrint('prefs: $e');
  }
}

/// The Offshoot tab's own setting, under Settings › App.
final offshootModule = FeatureModule(
  id: 'offshoot',
  settingsEntries: [
    SettingsEntry(
      id: 'show_offshoot',
      order: 10,
      section: SettingsSection.app,
      visible: () => prefsStore != null,
      builder:
          (_) => ValueListenableBuilder<bool>(
            valueListenable: offshootHiddenNow,
            builder:
                (_, hidden, _) =>
                    offshootSwitchRow(show: !hidden, onChanged: _setShow),
          ),
    ),
  ],
);

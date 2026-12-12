import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/features/tour/tour.dart';
import 'package:cgpa_calculator/shared/settings_item.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:flutter/material.dart';

/// The Settings "Replay the tour" row, tapping [onTap].
Widget replayTourRow(VoidCallback onTap) => KeyedSubtree(
  key: tourKey('set.replay'),
  child: SettingsItem(
    icon: Icons.play_circle_outline_rounded,
    label: 'Replay the tour',
    subtitle: 'Whole tour or one chapter',
    onTap: onTap,
  ),
);

/// The guided tour: its replay row under Settings › App, for students only
/// (U8), like the first-run tour.
final tourModule = FeatureModule(
  id: 'tour',
  settingsEntries: [
    SettingsEntry(
      id: 'replay_tour',
      order: 20,
      section: SettingsSection.app,
      visible: () => workingAs.value == null && viewAs.value == null,
      builder: (context) => replayTourRow(() => replayTour(context)),
    ),
  ],
);

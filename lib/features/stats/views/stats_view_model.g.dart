// GENERATED from tools/figma/design/screens/s_stats.json by tools/figma/codegen.mjs — do not edit.
// Figma 53jYX8qOcJyFvDODpPwl7r node 68:3372.

import 'package:flutter/widgets.dart';

sealed class StatsState {
  const StatsState();
}

/// The Progress tab: where the CGPA lands.
final class StatsProgression extends StatsState {
  const StatsProgression({required this.hasMinor, required this.body});
  final bool hasMinor;
  final Widget body;
}

/// The Degree tab: credits done for each requirement.
final class StatsDegree extends StatsState {
  const StatsDegree({
    required this.eyebrow,
    required this.hasMinor,
    required this.body,
  });
  final String eyebrow;
  final bool hasMinor;
  final Widget body;
}

/// The Minor tab, for students with a minor.
final class StatsMinor extends StatsState {
  const StatsMinor({required this.eyebrow, required this.body});
  final String eyebrow;
  final Widget body;
}

/// New batches whose degree rules are not in yet: no tabs.
final class StatsComingSoon extends StatsState {
  const StatsComingSoon({required this.eyebrow, required this.body});
  final String eyebrow;
  final Widget body;
}

class StatsActions {
  const StatsActions({required this.onBack, required this.onSelectTab});
  final VoidCallback onBack;
  final void Function(String) onSelectTab;
}

import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/tour_key.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:flutter/material.dart';

/// The three tabs of Stats.
enum StatsTab { progression, degree, minor }

/// The tab pills under the Stats header, with the gaps around them. Code-owned: the tour key
/// and the pill height are not expressible in Figma.
class StatsTabs extends StatelessWidget {
  const StatsTabs({
    super.key,
    required this.selected,
    required this.minor,
    required this.onSelect,
  });

  /// A [StatsTab] name.
  final String selected;

  /// The Minor tab shows only when a minor is chosen.
  final bool minor;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.gutter, 14, Space.gutter, 14),
    child: Row(
      children: [
        for (final v in StatsTab.values)
          if (v != StatsTab.minor || minor) ...[
            if (v != StatsTab.values.first) const SizedBox(width: 7),
            Expanded(
              child: KeyedSubtree(
                key: v == StatsTab.degree ? tourKey('stats.degree') : null,
                child: PillButton(
                  label: switch (v) {
                    // Short enough for three tabs at 320 × 1.5.
                    StatsTab.progression => 'Progress',
                    StatsTab.degree => 'Degree',
                    StatsTab.minor => 'Minor',
                  },
                  selected: selected == v.name,
                  onPressed: () => onSelect(v.name),
                  height: 38,
                  expand: true,
                ),
              ),
            ),
          ],
      ],
    ),
  );
}

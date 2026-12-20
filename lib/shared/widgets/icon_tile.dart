import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

/// A row's leading icon on a 34 px rounded tile; amber for an action that
/// needs care (Hand over).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.amber = false, this.mint = false});
  final IconData icon;
  final bool amber, mint;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final t = p.noticeTone;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color:
            amber
                ? t.fill
                : mint
                ? p.hero
                : p.surfaceSunken,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(
        icon,
        size: 17,
        color:
            amber
                ? t.text
                : mint
                ? p.onHero
                : p.icon,
      ),
    );
  }
}

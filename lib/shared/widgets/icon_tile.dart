import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'icon_tile.style.g.dart';

/// A row's leading icon on a 34 px rounded tile; amber for an action that
/// needs care (Hand over).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.amber = false, this.mint = false});
  final IconData icon;
  final bool amber, mint;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      width: IconTileStyle.size,
      height: IconTileStyle.size,
      decoration: BoxDecoration(
        color:
            amber
                ? IconTileStyle.amberFill(p)
                : mint
                ? IconTileStyle.mintFill(p)
                : IconTileStyle.fill(p),
        borderRadius: BorderRadius.circular(IconTileStyle.radius),
      ),
      child: Icon(
        icon,
        size: IconTileStyle.iconSize,
        color:
            amber
                ? IconTileStyle.amberInk(p)
                : mint
                ? IconTileStyle.mintInk(p)
                : IconTileStyle.ink(p),
      ),
    );
  }
}

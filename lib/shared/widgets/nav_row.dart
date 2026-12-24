import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:flutter/material.dart';

part 'nav_row.style.g.dart';

/// Icon, title, a muted line under it, and a chevron; the whole row taps.
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.accent = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// The mint square, for the primary action in a group.
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return CardRow(
      leading: Container(
        width: NavRowStyle.tileSize,
        height: NavRowStyle.tileSize,
        decoration: BoxDecoration(
          color: NavRowStyle.fill(p, accent),
          borderRadius: BorderRadius.circular(NavRowStyle.tileRadius),
        ),
        child: Icon(
          icon,
          size: NavRowStyle.iconSize,
          color: NavRowStyle.ink(p, accent),
        ),
      ),
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:flutter/material.dart';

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
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: accent ? p.hero : p.surfaceSunken,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 17, color: accent ? p.onHero : p.icon),
      ),
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

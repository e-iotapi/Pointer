import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';

/// The ink card in both modes: a mint eyebrow, then a line of [text] or
/// any [children].
class InkCard extends StatelessWidget {
  const InkCard({
    super.key,
    required this.eyebrow,
    this.text,
    this.children = const [],
  });
  final String eyebrow;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppCard(
      color: p.navBackground,
      // Dark mode's ink is the card colour, so outline it to keep it set apart.
      border: p.isDark ? BorderSide(color: p.hero) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow,
            style: AppStyle.of(
              context,
            ).text.label.copyWith(color: p.hero, letterSpacing: 1.2),
          ),
          const SizedBox(height: 6),
          if (text != null)
            Text(
              text!,
              style: AppStyle.of(
                context,
              ).text.caption.copyWith(height: 1.45, color: p.navIcon),
            ),
          ...children,
        ],
      ),
    );
  }
}

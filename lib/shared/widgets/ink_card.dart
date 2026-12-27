import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';

part 'ink_card.style.g.dart';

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
      color: InkCardStyle.fill(p),
      // Dark mode's ink is the card colour, so outline it to keep it set apart.
      border: p.isDark ? BorderSide(color: InkCardStyle.darkStroke(p)) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow,
            style: InkCardStyle.eyebrow(
              AppStyle.of(context),
            ).copyWith(color: InkCardStyle.eyebrowInk(p)),
          ),
          const SizedBox(height: InkCardStyle.eyebrowGap),
          if (text != null)
            Text(
              text!,
              style: InkCardStyle.text(
                AppStyle.of(context),
              ).copyWith(height: 1.45, color: InkCardStyle.textInk(p)),
            ),
          ...children,
        ],
      ),
    );
  }
}

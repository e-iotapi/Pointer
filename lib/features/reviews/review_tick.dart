import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

/// The board's 22-square tick: ink with a check when [on], a ring when not.
class ReviewTick extends StatelessWidget {
  const ReviewTick({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: on ? p.inverse : p.surface,
        borderRadius: BorderRadius.circular(7),
        border: on ? null : Border.all(color: p.outline, width: 1.5),
      ),
      child:
          on ? Icon(Icons.check_rounded, size: 16, color: p.onInverse) : null,
    );
  }
}

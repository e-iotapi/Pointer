import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

/// "Retired", beside a course the catalogue no longer offers. The word
/// carries it; the outline only sets it apart from the title.
class RetiredTag extends StatelessWidget {
  const RetiredTag({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: p.surfaceSunken,
        border: Border.all(color: p.outline),
        borderRadius: BorderRadius.circular(AppStyle.of(context).shape.check),
      ),
      child: Text(
        'Retired',
        maxLines: 1,
        style: AppStyle.of(context).text.caption.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: p.textMuted,
        ),
      ),
    );
  }
}

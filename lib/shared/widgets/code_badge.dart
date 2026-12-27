import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:flutter/material.dart';

part 'code_badge.style.g.dart';

/// The colouring of a [CodeBadge].
enum CodeTone { neutral, first, second, selected, empty }

/// A course/degree code chip (§3.14): "A7", "B3", the empty dashed slot.
class CodeBadge extends StatelessWidget {
  const CodeBadge(this.code, {super.key, this.tone = CodeTone.neutral});
  final String code;
  final CodeTone tone;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    if (tone == CodeTone.empty) {
      return Container(
        width: CodeBadgeStyle.width,
        height: CodeBadgeStyle.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CodeBadgeStyle.radius),
          border: Border.all(
            color: CodeBadgeStyle.emptyStroke(p),
            width: CodeBadgeStyle.emptyStrokeWidth,
          ),
        ),
      );
    }
    return Container(
      width: CodeBadgeStyle.width,
      height: CodeBadgeStyle.height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: CodeBadgeStyle.fill(p, tone),
        borderRadius: BorderRadius.circular(CodeBadgeStyle.radius),
      ),
      child: Text(
        code,
        style: CodeBadgeStyle.label(
          AppStyle.of(context),
        ).copyWith(color: CodeBadgeStyle.ink(p, tone)),
      ),
    );
  }
}

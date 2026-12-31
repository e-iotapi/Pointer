import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';

/// The rare official grades ([rareGrades]) of a grade picker, folded under
/// "More grades" so the common ones stay one tap away. Open from the start
/// when the course already has one of them.
class MoreGrades extends StatefulWidget {
  const MoreGrades({
    super.key,
    required this.current,
    required this.pill,
    this.color,
  });

  /// The stored value picked now.
  final int current;

  /// One pill in the picker's own look, for a grade's name and stored value.
  final Widget Function(String name, int value) pill;

  /// The toggle's colour where the picker is not on the page's own surface.
  final Color? color;

  @override
  State<MoreGrades> createState() => _MoreGradesState();
}

class _MoreGradesState extends State<MoreGrades> {
  late bool _open = rareGrades.any(
    (g) => reversegradecalc(g) == widget.current,
  );

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? AppPalette.of(context).textMuted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.minTouch),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'More grades',
                      style: TypeScale.caption.copyWith(color: color),
                    ),
                  ),
                  Icon(
                    _open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final g in rareGrades)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: Sizes.minTouch),
                  child: IntrinsicWidth(
                    child: widget.pill(g, reversegradecalc(g)),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

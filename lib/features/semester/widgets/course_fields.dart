import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:cgpa_calculator/features/semester/widgets/grade_menu.dart';
import 'package:cgpa_calculator/features/semester/widgets/more_grades.dart';
import 'package:flutter/material.dart';

/// Every grade as a six-column grid of 31 px pills, then Ongoing and Not
/// yet as two half-width pills. Tapping the selected one clears it.
class GradeGrid extends StatelessWidget {
  const GradeGrid({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  static final _grades = [
    for (final g in letterGrades)
      (g.replaceAll('-', '−'), reversegradecalc(g), false),
    for (final (g, _) in specialGrades) (g, reversegradecalc(g), true),
  ];

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    Widget pill(String text, int grade, {bool quiet = false, double pad = 2}) {
      final on = value == grade;
      return Semantics(
        button: true,
        selected: on,
        label: 'Grade $text',
        child: Material(
          color: on ? p.inverse : p.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap:
                () => onChanged(
                  on && grade != GradeCode.clr ? GradeCode.clr : grade,
                ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 31),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad, vertical: 4),
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: TypeScale.caption.copyWith(
                      fontSize: 12.5,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                      color:
                          on
                              ? p.onInverse
                              : quiet
                              ? p.icon
                              : p.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget row(List<Widget> cells) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in cells.indexed) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(child: c),
            ],
          ],
        ),
      ),
    );

    return Column(
      children: [
        for (var r = 0; r < _grades.length; r += 6)
          row([
            for (var i = r; i < r + 6; i++)
              i < _grades.length
                  ? pill(_grades[i].$1, _grades[i].$2, quiet: _grades[i].$3)
                  : const SizedBox(),
          ]),
        row([
          pill('Ongoing', GradeCode.ongoing, quiet: true),
          pill('Not yet', GradeCode.clr, quiet: true),
        ]),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: MoreGrades(
            current: value,
            pill: (name, grade) => pill(name, grade, quiet: true, pad: 10),
          ),
        ),
      ],
    );
  }
}

/// A capitalised field label with an optional hint under the field.
class FieldSection extends StatelessWidget {
  const FieldSection({
    super.key,
    required this.label,
    required this.child,
    this.note,
  });

  final String label;
  final Widget child;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: TypeScale.label.copyWith(color: p.textMuted)),
          const SizedBox(height: Space.xs),
          child,
          if (note != null) ...[
            const SizedBox(height: Space.xs),
            Text(note!, style: TypeScale.caption.copyWith(color: p.textMuted)),
          ],
        ],
      ),
    );
  }
}

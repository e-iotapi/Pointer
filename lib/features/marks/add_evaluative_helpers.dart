import 'package:cgpa_calculator/core/grading/marks.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/shared/format.dart';
import 'package:flutter/widgets.dart';

/// One part's text fields on the add-evaluative page.
class EvalPartFields {
  EvalPartFields([EvalPart? p])
    : name = TextEditingController(text: p?.name ?? ''),
      marks = TextEditingController(
        text: p?.marks == null ? '' : marks2(p!.marks!),
      ),
      // A seeded component has no out-of yet: blank, not "0".
      outOf = TextEditingController(
        text: p == null || p.outOf <= 0 ? '' : marks2(p.outOf),
      ),
      average = TextEditingController(
        text: p?.average == null ? '' : marks2(p!.average!),
      ),
      date = p?.date;

  /// A copy of [f] to fill in: the next name, the same out-of, no marks.
  EvalPartFields.after(EvalPartFields f)
    : name = TextEditingController(text: nextName(f.name.text)),
      marks = TextEditingController(),
      outOf = TextEditingController(text: f.outOf.text),
      average = TextEditingController(),
      date = null;

  final TextEditingController name, marks, outOf, average;
  String? date;

  EvalPart? toPart(bool single) {
    final o = double.tryParse(outOf.text);
    if (o == null || o <= 0) return null;
    return EvalPart(
      name: single ? '' : name.text.trim(),
      marks: double.tryParse(marks.text),
      outOf: o,
      date: date,
      average: double.tryParse(average.text),
    );
  }

  void dispose() {
    name.dispose();
    marks.dispose();
    outOf.dispose();
    average.dispose();
  }
}

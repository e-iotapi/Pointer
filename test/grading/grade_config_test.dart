import 'dart:io';

import 'package:cgpa_calculator/core/grading/grade_config.dart';
import 'package:cgpa_calculator/core/grading/grade_scale.dart';
import 'package:flutter_test/flutter_test.dart';

const _true = [
  'Excellent', 'Outstanding', 'Very Good', 'Good', 'Above Average', 'Average',
  'Below Average', 'Fair', 'Poor', 'Acceptable', 'Unacceptable', 'S', 'U',
  'Continuing', 'GA', 'TGA', 'I', //
];
const _false = ['AU', 'RRA'];

void main() {
  test('the generated file matches config/grades.toml', () {
    expect(
      gradesTomlSource,
      File('config/grades.toml').readAsStringSync(),
      reason: 'config/grades.toml changed: run python3 tools/gen_grades.py',
    );
  });

  test('the 19 configured labels, each a known negative code', () {
    expect(gradeConfig.keys.toSet(), {..._true, ..._false});
    for (final k in gradeConfig.keys) {
      expect(gradeValues[k], isNotNull, reason: k);
      expect(gradeValues[k]!, lessThan(0), reason: k);
    }
  });

  test('creditGrades holds the codes of the true labels', () {
    expect(creditGrades, {for (final l in _true) gradeValues[l]!});
  });

  test('creditsWithoutPoints', () {
    for (final l in ['GD', ..._true]) {
      expect(creditsWithoutPoints(gradeValues[l]!), isTrue, reason: l);
    }
    for (final l in [..._false, 'NC', 'CLR', 'RC', 'W', 'ONG']) {
      expect(creditsWithoutPoints(gradeValues[l]!), isFalse, reason: l);
    }
    for (final l in ['A', 'A-', 'B', 'B-', 'C', 'C-', 'D', 'E']) {
      expect(creditsWithoutPoints(gradeValues[l]!), isFalse, reason: l);
    }
  });
}

import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a stored dubai campus never crashes', () {
    expect(Campus.named('dubai'), isNull);
    expect(Campus.named('nowhere'), isNull);
    expect(campusName('dubai'), 'dubai');
    expect(programmesAt(Campus.named('dubai')), isNotEmpty);
    expect(campusOfAddress('f20204153@dubai.bits-pilani.ac.in'), isNull);
    expect(isStudentAddress('f20204153@dubai.bits-pilani.ac.in'), isFalse);
  });
}

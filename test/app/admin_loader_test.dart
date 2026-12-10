import 'package:cgpa_calculator/app/router.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a failed admin load is not cached', () async {
    var calls = 0;
    adminLoader = () async {
      if (++calls == 1) throw StateError('offline');
    };
    await expectLater(loadAdmin(), throwsStateError);
    await loadAdmin();
    expect(calls, 2);
  });
}

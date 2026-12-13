import 'package:cgpa_calculator/app/deferred.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('failed load shows Retry; Retry loads the page', (t) async {
    var calls = 0;
    final lib = DeferredLib(() async {
      if (++calls == 1) throw StateError('offline');
    });
    await t.pumpWidget(MaterialApp(home: lib.page(() => const Text('page'))));
    await t.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('page'), findsNothing);
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
    expect(calls, 2);
  });

  test('a failed load is not cached; a good one is shared', () async {
    var calls = 0;
    final lib = DeferredLib(() async {
      if (++calls == 1) throw StateError('x');
    });
    await expectLater(lib.load(), throwsStateError);
    await lib.load();
    await lib.load();
    expect(calls, 2);
  });
}

import 'dart:async';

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

  testWidgets('while loading, an AppBar Back leaves the page', (t) async {
    final gate = Completer<void>();
    final lib = DeferredLib(() => gate.future);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Text('home')),
    );
    unawaited(
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => lib.page(() => const Text('page')),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('home'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    gate.complete();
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

  testWidgets('switching from a loaded lib to an unloaded one shows the '
      'spinner, not B\'s page', (t) async {
    final a = DeferredLib(() async {});
    await a.load();
    final gate = Completer<void>();
    final b = DeferredLib(() => gate.future);
    var bBuilt = false;
    Widget host(DeferredLib l, Widget Function() p) =>
        MaterialApp(home: l.page(p));
    await t.pumpWidget(host(a, () => const Text('A')));
    expect(find.text('A'), findsOneWidget);
    await t.pumpWidget(
      host(b, () {
        bBuilt = true;
        return const Text('B');
      }),
    );
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(bBuilt, isFalse);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
  });
}

import 'package:cgpa_calculator/core/live/live_heads.dart' show liveMoved;
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a server-only screen that loaded keeps its data on an offline '
      'reload', (t) async {
    var n = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Loaded<String>(
          serverOnly: true,
          offline: () => true,
          load: () async => n++ == 0 ? 'data' : throw StateError('offline'),
          builder:
              (_, v, reload) => TextButton(onPressed: reload, child: Text(v)),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('data'), findsOneWidget);
    await t.tap(find.text('data'));
    await t.pumpAndSettle();
    expect(find.text('data'), findsOneWidget);
    expect(find.text('No connection'), findsNothing);
  });

  for (final live in [true, false]) {
    testWidgets('a live marker move ${live ? 'reloads' : 'does not reload'} '
        'with liveReload: $live', (t) async {
      var n = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Loaded<int>(
            liveReload: live,
            load: () async => ++n,
            builder: (_, v, _) => Text('loads $v'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('loads 1'), findsOneWidget);
      liveMoved.value++;
      await t.pumpAndSettle();
      expect(n, live ? 2 : 1);
    });
  }
}

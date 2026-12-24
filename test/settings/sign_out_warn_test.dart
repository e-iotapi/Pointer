// SYNC-02: sign-out asks first when edits are not on the server yet.
import 'package:cgpa_calculator/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<bool?> ask(WidgetTester t, bool unsynced, String? tap) async {
    bool? out;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (c) => TextButton(
                onPressed: () async => out = await mayLeave(c, unsynced),
                child: const Text('go'),
              ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    if (tap != null) {
      expect(find.text('Sign out?'), findsOneWidget);
      await t.tap(find.text(tap));
      await t.pumpAndSettle();
    }
    return out;
  }

  testWidgets('clean: no dialog, goes on', (t) async {
    expect(await ask(t, false, null), isTrue);
    expect(find.text('Sign out?'), findsNothing);
  });

  testWidgets('dirty: Cancel stays signed in', (t) async {
    expect(await ask(t, true, 'Cancel'), isFalse);
  });

  testWidgets('dirty: Sign out goes on', (t) async {
    expect(await ask(t, true, 'Sign out'), isTrue);
  });
}

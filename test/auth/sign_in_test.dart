import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/features/auth/sign_in_view.dart';
import 'package:cgpa_calculator/features/auth/test_account_sheet.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('sign-in says Pointer and fits 320, 768, 1440 and 200% text', (
    t,
  ) async {
    var taps = 0;
    for (final (size, scale) in const [
      (Size(320, 640), 1.0),
      (Size(768, 1024), 1.0),
      (Size(1440, 900), 1.0),
      (Size(320, 640), 2.0),
    ]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          builder:
              (c, child) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: SignInView(busy: false, onSignIn: () => taps++),
        ),
      );
      expect(t.takeException(), isNull, reason: '$size $scale');
    }
    expect(find.text('Pointer'), findsOneWidget);
    expect(
      find.text('Reviews and resources for every course, from BITSians'),
      findsOneWidget,
    );
    expect(find.textContaining('never uploaded'), findsOneWidget);
    await t.ensureVisible(find.bySemanticsLabel('Continue with Google'));
    await t.tap(find.bySemanticsLabel('Continue with Google'));
    expect(taps, 1);
  });

  testWidgets('the button sits at the bottom', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: SignInView(busy: false, onSignIn: () {}),
      ),
    );
    expect(
      t.getBottomLeft(find.byType(PrimaryButton)).dy,
      greaterThan(844 - 120),
    );
  });

  testWidgets('privacy lines and footer', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: SignInView(busy: false, onSignIn: () {}),
      ),
    );
    expect(find.textContaining('never carry your name'), findsOneWidget);
    expect(find.text('Built By Siddharth Mishra'), findsOneWidget);
  });

  // Staging's Use test account opens the list from the screen itself
  // (owner, 2026-10-06: it did nothing from the app's root).
  testWidgets('Use test account lists the accounts, then asks a password', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: SignInView(
          busy: false,
          onSignIn: () {},
          onTestSignIn: pickTestAccount,
        ),
      ),
    );
    await t.tap(find.text('Use test account'));
    await t.pumpAndSettle();
    expect(find.text('Test accounts'), findsOneWidget);
    await t.tap(find.text('student_dual'));
    await t.pumpAndSettle();
    expect(find.text('Password'), findsOneWidget);
  });
}

// A server-only screen offline with nothing saved: the old error notice
// (before) and the kit's No connection (after), light and dark.
@Tags(['ui_render'])
library;

import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';

Widget _screen({required bool serverOnly}) => Scaffold(
  body: SafeArea(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(eyebrow: 'GOA', title: 'Resources'),
        Expanded(
          child: Loaded<int>(
            serverOnly: serverOnly,
            offline: () => true,
            load: () => Future<int>.error('[cloud_firestore/unavailable]'),
            builder: (_, _, _) => const SizedBox(),
          ),
        ),
      ],
    ),
  ),
);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
  });

  for (final (name, only) in [('nc_before_error', false), ('nc_after', true)]) {
    testWidgets(name, (t) async {
      final errors = await renderScreen(
        t,
        name,
        () => _screen(serverOnly: only),
      );
      expectRender(name, errors, const {});
    });
  }
}

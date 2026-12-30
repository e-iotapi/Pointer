// Every lib/shared/widgets widget, in every AppStyle x AppScheme, light and
// dark (docs/topics/05_ui_and_routing.md, ui_check gallery).
//
//   SHOTS_DIR=/some/dir flutter test test/ui/gallery_test.dart
@Tags(['ui_render'])
library;

import 'package:cgpa_calculator/shared/theme/scheme.dart';
import 'package:cgpa_calculator/shared/theme/style.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';
import 'gallery_entries.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
  });

  for (final style in AppStyle.all) {
    for (final scheme in AppScheme.all) {
      for (final e in galleryEntries) {
        final name = 'gallery_${e.name}_${style.id}_${scheme.id}';
        testWidgets(name, (t) async {
          final errors = await renderScreen(
            t,
            name,
            () => Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(Space.gutter),
                children: [
                  for (final v in e.variants)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: v,
                    ),
                ],
              ),
            ),
            style: style,
            scheme: scheme,
          );
          expectRender(name, errors, const {});
        });
      }
    }
  }
}

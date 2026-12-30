// Load on open: Reviews, a course, a professor and Representatives opened
// for the first time while the data is still coming (nothing saved yet).
// Light and dark at 390 and 320, and 320 at 150% text.
//
//   SHOTS_DIR=/some/dir flutter test test/ui/load_on_open_loading_test.dart
@Tags(['ui_render'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';
import 'load_on_open_cards.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    await clearSaved();
  });

  for (final (name, screen, tall) in cards) {
    testWidgets('${name}_loading', (t) async {
      final errors = await renderScreen(
        t,
        '${name}_loading',
        over(HangDb(), screen),
        tall: tall,
        open: shot2x('${name}_loading'),
      );
      expectRender('${name}_loading', errors, const {});
    });
  }
}

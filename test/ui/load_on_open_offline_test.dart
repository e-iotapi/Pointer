// Load on open: the same four screens opened for the first time with no
// connection (nothing saved): the kit's No connection card.
//
//   SHOTS_DIR=/some/dir flutter test test/ui/load_on_open_offline_test.dart
@Tags(['ui_render'])
library;

import 'package:cgpa_calculator/core/platform/online_stub.dart' as net;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';
import 'load_on_open_cards.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await seedAll();
    await clearSaved();
    net.stubOnline = false;
  });
  tearDownAll(() => net.stubOnline = true);

  for (final (name, screen, tall) in cards) {
    testWidgets('${name}_offline', (t) async {
      final errors = await renderScreen(
        t,
        '${name}_offline',
        over(DownDb(), screen),
        tall: tall,
        open: shot2x('${name}_offline'),
      );
      expectRender('${name}_offline', errors, const {});
    });
  }
}

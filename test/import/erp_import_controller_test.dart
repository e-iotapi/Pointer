import 'package:cgpa_calculator/features/import/erp_import_controller.dart';
import 'package:flutter_test/flutter_test.dart';

ErpImportController _c({
  bool setup = true,
  List<String>? toasts,
  bool confirm = true,
  List<(String, int)>? switched,
}) => ErpImportController(
  setup: setup,
  toast: (m) => toasts?.add(m),
  preview: (_, _, _) async => true,
  confirmDegree: (_, _) async => confirm,
  switchDegree: (d, b) async => switched?.add((d, b)),
);

void main() {
  test('degreeNames joins the programmes, skipping "--"', () {
    expect(ErpImportController.degreeNames('B3--'), isNot(contains('+')));
    expect(ErpImportController.degreeNames('B3A7'), contains(' + '));
  });

  test('adoptText differs in setup and from Settings', () {
    final s = _c().adoptText('B3A7', 23);
    expect(s.$1, "Use your sheet's degree?");
    expect(
      s.$2,
      contains(
        '20'
        '23 batch',
      ),
    );
    expect(s.$2, contains('Pointer will set that up instead'));
    final t = _c(setup: false).adoptText('B3A7', 23);
    expect(t.$1, 'Set your degree first');
    expect(t.$2, contains('Changing them clears your grades.'));
  });

  test('adoptSheetDegree writes only when the student agrees', () async {
    final done = <(String, int)>[];
    expect(await _c(switched: done).adoptSheetDegree('B3A7', 23), isTrue);
    expect(done, [('B3A7', 23)]);
    final none = <(String, int)>[];
    expect(
      await _c(confirm: false, switched: none).adoptSheetDegree('B3A7', 23),
      isFalse,
    );
    expect(none, isEmpty);
  });

  test('an unreadable PDF toasts and imports nothing', () async {
    final toasts = <String>[];
    final c = _c(toasts: toasts);
    expect(await c.import(() async => throw 'timeout reading'), isFalse);
    expect(toasts.single, contains('took too long'));
    expect(await c.import(() async => throw 'bad'), isFalse);
    expect(toasts.last, contains('Could not read that PDF'));
  });

  test('picking nothing imports nothing and leaves no error', () async {
    final c = _c();
    var saved = false;
    await c.choose(() async => null, () => saved = true);
    expect(saved, isFalse);
    expect(c.busy, isFalse);
    expect(c.error, isNull);
  });

  test('a read that is not a sheet leaves the page with its error', () async {
    final c = _c();
    await c.choose(() async => 'not json', () {});
    expect(c.busy, isFalse);
    expect(c.error, contains('nothing was changed'));
  });
}

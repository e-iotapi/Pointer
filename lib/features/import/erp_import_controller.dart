import 'package:cgpa_calculator/core/models/programmes.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/storage/courses.dart';
import 'package:cgpa_calculator/core/storage/stats.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/features/import/import_plan.dart';
import 'package:cgpa_calculator/features/import/performance_sheet.dart';
import 'package:flutter/foundation.dart';

/// A marked line per import stage, so a failure on a phone can be read off
/// chrome://inspect rather than guessed at.
void importLog(String stage) => debugPrint('[Pointer import] $stage');

/// The ERP import's state and steps: read the sheet, plan, preview, apply.
/// The page supplies what needs a screen: toast, preview, confirmDegree
/// and the degree write switchDegree.
class ErpImportController extends ChangeNotifier {
  ErpImportController({
    required this.setup,
    required this.toast,
    required this.preview,
    required this.confirmDegree,
    required this.switchDegree,
  });

  /// True during setup (step 2); false from Settings.
  final bool setup;
  final void Function(String) toast;
  final Future<bool> Function(
    PerformanceSheet sheet,
    ImportPlan plan,
    bool newNeeds,
  )
  preview;

  /// Asks about a sheet for another degree: its title and body.
  final Future<bool> Function(String title, String body) confirmDegree;

  /// Writes the sheet's degree and batch and reseeds the courses.
  final Future<void> Function(String d, int b) switchDegree;

  bool busy = false;

  /// What went wrong last time, shown on the page itself.
  String? error;
  bool _disposed = false;

  /// Where [import] is, for `erp_import_failed`: parse, match or apply.
  String _stage = 'parse';

  bool get alive => !_disposed;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _set({bool? busy, String? error, bool clearError = false}) {
    if (busy != null) this.busy = busy;
    if (clearError) this.error = null;
    if (error != null) this.error = error;
    if (!_disposed) notifyListeners();
  }

  /// Imports the sheet [read] returns; [onSaved] runs once grades are in.
  Future<void> choose(
    Future<String?> Function() read,
    void Function() onSaved,
  ) async {
    _set(busy: true, clearError: true);
    try {
      if (await import(read) && alive) {
        importLog('saved');
        toast('Imported from your ERP sheet');
        onSaved();
      }
    } catch (e, st) {
      // No failure may leave a blank screen: the page stays, and says so.
      importLog('failed: $e\n$st');
      TelemetryFunnels.erpImportFailed(_stage, e);
      if (alive) {
        _set(
          error:
              'Something went wrong reading that sheet, and nothing was '
              'changed. Try again, or enter grades by hand. ($e)',
        );
      }
    } finally {
      if (alive) _set(busy: false);
    }
  }

  /// True once the sheet's grades are saved.
  Future<bool> import(Future<String?> Function() read) async {
    importLog('picking');
    TelemetryFunnels.erpImportStarted();
    _stage = 'parse';
    String? json;
    try {
      json = await read();
    } catch (e) {
      importLog('pdf unreadable: $e');
      TelemetryFunnels.erpImportFailed('parse', e);
      if (alive) {
        toast(
          '$e'.contains('timeout')
              ? 'Reading that PDF took too long. Check your connection and '
                  'try again.'
              : 'Could not read that PDF. Is it the one from ERP?',
        );
      }
      return false;
    }
    if (json == null || !alive) return false;
    importLog('read ${json.length} chars');
    final (:width, :items) = pdfTextFromJson(json);
    // The text is parsed from here on; let the raw copy go.
    json = null;
    importLog('parsing ${items.length} items');
    final s = AppSettings.instance;
    var sheet = parsePerformanceSheet(
      items,
      pageWidth: width,
      batch: s.batch,
      discipline: s.discipline,
    );
    if (sheet.rows.isEmpty) {
      TelemetryFunnels.erpImportFailed(
        'parse',
        const FormatException('no rows'),
      );
      toast('No courses found. Use the Performance Sheet from ERP.');
      return false;
    }
    final d = sheet.discipline, b = sheet.batch;
    if ((d != null && d != s.discipline) || (b != null && b != s.batch)) {
      if (!await adoptSheetDegree(d ?? s.discipline, b ?? s.batch)) {
        return false;
      }
      sheet = parsePerformanceSheet(
        items,
        pageWidth: width,
        batch: AppSettings.instance.batch,
        discipline: AppSettings.instance.discipline,
      );
    }
    if (!alive) return false;
    importLog('parsed ${sheet.rows.length} rows; planning');
    _stage = 'match';
    final plan = planImport(
      sheet,
      storedCourses(),
      discipline: AppSettings.instance.discipline,
    );
    importLog('previewing');
    final needs = sheet.degreeNeeds(AppSettings.instance.discipline);
    final newNeeds = needs != null && needs != degreeNeeds;
    if (!await preview(sheet, plan, newNeeds)) return false;
    importLog('applying');
    _stage = 'apply';
    if (newNeeds) await setDegreeNeeds(needs);
    await applyCourseImport(remove: plan.remove, put: plan.put, add: plan.add);
    TelemetryFunnels.erpImportCompleted(courseCount: sheet.rows.length);
    return true;
  }

  /// "Goa..." names of the programmes in discipline [d] joined with " + ".
  static String degreeNames(String d) => [
    d.substring(0, 2),
    d.substring(2, 4),
  ].where((h) => h != '--').map(programmeName).join(' + ');

  /// The dialog's title and body for a sheet of degree [d], batch [b].
  (String, String) adoptText(String d, int b) => (
    setup ? 'Use your sheet\'s degree?' : 'Set your degree first',
    'This sheet is for ${degreeNames(d)}, 20$b batch. ${setup ? 'Pointer will set '
            'that up instead, then import.' : 'Change your degree and batch '
            'in Settings, then import again. Changing them clears your '
            'grades.'}',
  );

  /// The sheet is for another degree or batch. During setup nothing is lost
  /// by switching to it; from Settings it would clear grades, so the student
  /// changes it there on purpose.
  Future<bool> adoptSheetDegree(String d, int b) async {
    final (title, body) = adoptText(d, b);
    if (!await confirmDegree(title, body)) return false;
    await switchDegree(d, b);
    return true;
  }
}

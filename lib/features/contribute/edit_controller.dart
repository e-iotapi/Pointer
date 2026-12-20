import 'package:cgpa_calculator/shared/sheets/link_sheet.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:flutter/widgets.dart';

/// Editing one of my links: the two fields, their errors and the save.
class EditController extends ChangeNotifier {
  EditController({Future<void> Function(Resource)? update})
    : _update = update ?? ((r) => resourceStore!.updateOwn(r));

  final Future<void> Function(Resource) _update;

  final title = TextEditingController(), url = TextEditingController();
  bool filled = false, busy = false;
  String? titleError, urlError, error;
  bool _disposed = false;

  /// Puts [r]'s text in the fields the first time only.
  void fill(Resource r) {
    if (filled) return;
    filled = true;
    title.text = r.title;
    url.text = r.url;
  }

  /// Checks the fields, then saves; true when the link was saved.
  Future<bool> save(Resource r) async {
    final t = title.text.trim(), u = url.text.trim();
    titleError = t.isEmpty ? 'Give the link a name.' : null;
    urlError = isWebLink(u) ? null : 'Paste a full web address.';
    error = null;
    notifyListeners();
    if (titleError != null || urlError != null) return false;
    busy = true;
    notifyListeners();
    try {
      await _update(r.copyWith(title: t, url: u));
      return true;
    } catch (e) {
      if (!_disposed) {
        busy = false;
        error = problem(e);
        notifyListeners();
      }
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    title.dispose();
    url.dispose();
    super.dispose();
  }
}

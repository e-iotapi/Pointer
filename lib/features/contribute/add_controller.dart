import 'package:cgpa_calculator/core/analytics/track.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/shared/sheets/link_sheet.dart';
import 'package:flutter/widgets.dart';

/// One link being typed: its two fields and their errors.
class AddRow {
  final name = TextEditingController(), url = TextEditingController();
  String? nameError, urlError;
  void dispose() {
    name.dispose();
    url.dispose();
  }
}

/// Adding a batch of links: the rows, where they belong, and the publish.
class AddController extends ChangeNotifier {
  AddController({bool course = false, this.stores}) : isCourse = course;

  /// Test seam: stands in for [resourceStore] and [publishesDirectly].
  final AddStores? stores;

  final rows = [AddRow()];
  final search = TextEditingController();
  bool isCourse;
  bool busy = false;
  String? dept, courseId, error;
  bool _disposed = false;

  /// How many rows have text (at least 1), for the button's count.
  int get count => rows
      .where(
        (r) => r.name.text.trim().isNotEmpty || r.url.text.trim().isNotEmpty,
      )
      .length
      .clamp(1, 999);

  /// The first department when a contributor has not picked one: their own
  /// if it is on the list.
  void defaultDept(List<String> depts) {
    dept ??=
        depts.contains(myContribDept()) ? myContribDept() : depts.firstOrNull;
  }

  void changed() => notifyListeners();

  void setCourse(bool v) {
    isCourse = v;
    notifyListeners();
  }

  void pickDept(String v) {
    dept = v;
    // The picked course belongs to the old department.
    if (isCourse && courseId != null && deptOf(courseId!) != v) {
      courseId = null;
    }
    notifyListeners();
  }

  void pickCourse(String? c) {
    courseId = c;
    if (c != null) dept = deptOf(c);
    notifyListeners();
  }

  void addRow() {
    rows.add(AddRow());
    notifyListeners();
  }

  /// Checks the rows, then saves them. Returns the message to show when the
  /// links went in; null when something was wrong or the save failed.
  Future<String?> publish(String campus) async {
    var ok = true;
    final filled = <AddRow>[];
    for (final r in rows) {
      final n = r.name.text.trim(), u = r.url.text.trim();
      if (n.isEmpty && u.isEmpty && rows.length > 1) continue;
      r.nameError = n.isEmpty ? 'Give the link a name.' : null;
      r.urlError = isWebLink(u) ? null : 'Paste a full web address.';
      ok &= r.nameError == null && r.urlError == null;
      filled.add(r);
    }
    final d = isCourse ? (courseId == null ? null : deptOf(courseId!)) : dept;
    error = d == null ? 'Choose where these links belong.' : null;
    if (!ok || d == null || filled.isEmpty) {
      notifyListeners();
      return null;
    }
    final links = [
      for (final r in filled)
        Resource(
          id: '',
          title: r.name.text.trim(),
          url: r.url.text.trim(),
          campus: campus,
          department: d,
          scope: isCourse ? 'course' : 'department',
          courseIds: isCourse ? [courseId!] : const [],
        ),
    ];
    // Where I hold publishDirectly the links go live; elsewhere they wait.
    final direct = stores?.direct ?? publishesDirectly(campus, d);
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (direct) {
        for (final l in links) {
          await (stores?.add ?? (l, a) => resourceStore!.add(l, actingFor: a))(
            l,
            isCourse ? courseId : null,
          );
        }
      } else {
        await (stores?.addBatch ??
            (l) => resourceStore!.addBatchAsContributor(l))(links);
      }
      track('resource_links_added', {
        'link_count': links.length,
        'campus': campus,
        'department': d,
        'scope': isCourse ? 'course' : 'department',
        'published_directly': direct,
      });
      return direct
          ? (links.length == 1 ? 'Link published' : 'Links published')
          : 'Sent for approval. Your links are live now.';
    } catch (e) {
      if (!_disposed) {
        busy = false;
        error = problem(e);
        notifyListeners();
      }
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final r in rows) {
      r.dispose();
    }
    search.dispose();
    super.dispose();
  }
}

/// What [AddController] writes through, replaceable in a test.
class AddStores {
  const AddStores({
    required this.direct,
    required this.add,
    required this.addBatch,
  });
  final bool direct;
  final Future<void> Function(Resource, String? actingFor) add;
  final Future<void> Function(List<Resource>) addBatch;
}

import 'package:cgpa_calculator/core/catalog/course_labels.dart';
import 'package:cgpa_calculator/core/resources/link_search.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:flutter/widgets.dart';

/// The Resources board's search: the box's text, the campus's links once
/// loaded, and what the query finds. The page only draws it.
class ResourcesController extends ChangeNotifier {
  ResourcesController({
    List<Resource>? Function(String campus)? peek,
    Future<List<Resource>>? Function(String campus)? load,
  }) : _peek = peek ?? ((c) => resourceStore?.peekAll(c)),
       _load = load ?? ((c) => resourceStore?.all(c));

  final List<Resource>? Function(String campus) _peek;
  final Future<List<Resource>>? Function(String campus) _load;

  final search = TextEditingController();
  final learner = QueryLearner();

  /// Every link on the campus; null until the first read lands.
  List<Resource>? links;
  bool _disposed = false;

  String get q => search.text.trim();

  List<Resource> results() => searchLinks(
    links ?? const [],
    q,
    also: queryPhrases(q).skip(1).toList(),
    learner: learner,
    courseTitle: courseTitle,
    departmentName: departmentName,
  );

  /// The box changed: redraw, and read the links the first time.
  void typed(String campus) {
    notifyListeners();
    links ??= _peek(campus);
    if (links == null) {
      _load(campus)?.then((l) {
        if (_disposed) return;
        links = l;
        notifyListeners();
      }, onError: (Object _) {});
    }
  }

  /// The person opened [r] from a search result.
  void picked(Resource r) => learner.picked(r.id);

  /// Back with a search open clears it.
  void clear() {
    search.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    learner.dispose();
    search.dispose();
    super.dispose();
  }
}

import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/grading/requirements.dart'
    show departments;
import 'package:cgpa_calculator/core/models/course_graph.dart';
import 'package:cgpa_calculator/core/models/course_names.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/search/hints.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/mastercourselist.dart';

/// The "counts as" tag for a course that belongs to no category.
const noCategory = 'CDCN';

/// A master-list course as a search result.
class CourseHit {
  const CourseHit({
    required this.id,
    required this.title,
    required this.credits,
    required this.category,
    this.heldIn,
  });

  final String id;
  final String title;
  final double credits;

  /// Default elective tag for the discipline.
  final String category;

  /// Semester that already holds this course, if any. Courses are keyed by
  /// id, so adding it again would move it.
  final String? heldIn;
}

/// The legacy electiveSetter, as a function of its inputs.
String categoryFor(String id, String discipline) {
  final dept = id.split(' ').first;
  if (dept == 'HSS' || dept == 'GS' || huel.contains(id)) {
    return Elective.humanity.tag;
  }
  if (del[discipline.substring(2, 4)]?.contains(id) ?? false) {
    return Elective.del2.tag;
  }
  if (del[discipline.substring(0, 2)]?.contains(id) ?? false) {
    return Elective.del1.tag;
  }
  if (nonelist.contains(id)) return noCategory;
  // The degree's own department, e.g. its projects (on no DEL list).
  if (departments[discipline.substring(2, 4)]?.contains(dept) ?? false) {
    return Elective.del2.tag;
  }
  if (departments[discipline.substring(0, 2)]?.contains(dept) ?? false) {
    return Elective.del1.tag;
  }
  return Elective.open.tag;
}

/// Matches on code or name, case- and space-insensitive. Codes that start
/// with the query rank first.
List<CourseHit> searchCourses(
  String query, {
  required Iterable<Course> held,
  required String discipline,
  List<Mastercourselist>? master,
  int limit = 40,
  QueryLearner? learner,
}) {
  // Synonyms and taught pairs widen it; each phrase's codes first.
  final found = (learner?.widen ?? widen)(
    query.trim(),
    (ph) => _found(ph.trim().toLowerCase(), master ?? catalog.master),
    (m) => m.id,
  );
  return [
    for (final m in found.take(limit))
      CourseHit(
        id: m.id,
        title: displayTitle(m.id, m.title),
        credits: m.credits,
        category: categoryFor(m.id, discipline),
        heldIn:
            held.where((c) => courseGraph.same(c.id, m.id)).firstOrNull?.sem,
      ),
  ];
}

List<Mastercourselist> _found(String q, Iterable<Mastercourselist> all) {
  if (q.isEmpty) return const [];
  final compact = q.replaceAll(' ', '');
  final byId = {for (final m in all) m.id: m};
  bool codeStarts(Mastercourselist m) =>
      m.id.toLowerCase().replaceAll(' ', '').startsWith(compact);
  final found =
      byId.values
          .where(
            (m) =>
                !isRetired(m.id) &&
                (codeStarts(m) ||
                    m.title.toLowerCase().contains(q) ||
                    m.id.toLowerCase().contains(q)),
          )
          .toList()
        ..sort((x, y) {
          final r = (codeStarts(x) ? 0 : 1) - (codeStarts(y) ? 0 : 1);
          return r != 0 ? r : x.id.compareTo(y.id);
        });
  return found;
}

/// Whether a course row matches a search box: by code, course name (the
/// shown title or the raw one), any professor, or a synonym or taught pair
/// of the query ([queryPhrases]). Case- and space-insensitive; a blank query
/// matches everything. The one row test of every course search box.
bool matchesCourseQuery(
  String query, {
  required String code,
  String title = '',
  Iterable<String> professors = const [],
}) {
  if (query.trim().isEmpty) return true;
  final fields = [code, displayTitle(code, title), title, ...professors];
  String compact(String s) => s.toLowerCase().replaceAll(' ', '');
  return queryPhrases(query.trim()).any(
    (ph) => fields.any(
      (f) =>
          textMatches(ph, f) ||
          (compact(ph).isNotEmpty && compact(f).contains(compact(ph))),
    ),
  );
}

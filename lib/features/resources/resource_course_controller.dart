import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/roles/activity_store.dart';
import 'package:cgpa_calculator/core/roles/contacts.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:flutter/foundation.dart';

/// What the course board draws: the department's links, the course's CR and
/// when the course last changed.
typedef ResourceCourseData =
    ({List<Resource> links, DirectoryEntry? cr, int? updated});

/// The first of [people] holding a live course grant for [courseId].
DirectoryEntry? crOf(List<DirectoryEntry> people, String courseId) {
  final now = DateTime.now();
  for (final e in people) {
    if (e
        .liveAt(now)
        .any((r) => r.role == GrantRole.course && r.scope == courseId)) {
      return e;
    }
  }
  return null;
}

/// The contact pills a CR chose to show, as (label, uri).
List<(String, String)> contactPills(DirectoryEntry cr) => [
  if (cr.shownEmail case final m?) ('Email', 'mailto:$m'),
  if (cr.whatsapp case final w?)
    ('WhatsApp', 'https://wa.me/${w.replaceAll(RegExp(r'[^0-9]'), '')}'),
  if (cr.phone case final t?) ('Call', 'tel:${t.replaceAll(' ', '')}'),
];

/// One course's board: what to read, what a reload is.
class ResourceCourseController extends ChangeNotifier {
  ResourceCourseController(this.courseId);
  final String courseId;

  /// Bumped to draw the loader afresh (after a link is saved).
  int loads = 0;

  String get dept => deptOf(courseId);

  void reload() {
    loads++;
    notifyListeners();
  }

  Future<ResourceCourseData> load(String campus) async => (
    links: await resourceStore!.department(campus, dept),
    cr: crOf(await contactStore!.directory(campus), courseId),
    // Last updated is a courtesy: a failed read leaves the text out.
    updated: (await ActivityStore(
      roleStore!.db,
    ).of(campus).catchError((_) => const Activity())).ofCourse(courseId),
  );

  /// The saved links draw at once; a CR or "Last updated" that is not saved
  /// is left out until the load fills it in (the directory is no longer
  /// prefetched).
  ResourceCourseData? peek(String campus) {
    final links = resourceStore?.peekDepartment(campus, dept);
    if (links == null) return null;
    final people = contactStore?.peekDirectory(campus);
    return (
      links: links,
      cr: people == null ? null : crOf(people, courseId),
      updated: ActivityStore(roleStore!.db).peekOf(campus)?.ofCourse(courseId),
    );
  }
}

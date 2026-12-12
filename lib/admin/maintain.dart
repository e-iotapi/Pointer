import 'dart:async';

import 'package:cgpa_calculator/admin/bulk_upload.dart';
import 'package:cgpa_calculator/core/search/hints.dart';
import 'package:cgpa_calculator/admin/dept_resources.dart';
import 'package:cgpa_calculator/admin/leaderboard_name.dart';
import 'package:cgpa_calculator/admin/offering_scale.dart';
import 'package:cgpa_calculator/admin/professors.dart';
import 'package:cgpa_calculator/admin/scheme_editor.dart';
import 'package:cgpa_calculator/admin/widgets.dart';
import 'package:cgpa_calculator/core/load/loaded.dart';
import 'package:cgpa_calculator/core/load/problem.dart';
import 'package:cgpa_calculator/shared/dates.dart';
import 'package:cgpa_calculator/shared/short_email.dart';
import 'package:cgpa_calculator/shared/widgets/section_label.dart';
import 'package:cgpa_calculator/shared/widgets/scope_chip.dart';
import 'package:cgpa_calculator/shared/widgets/note.dart';
import 'package:cgpa_calculator/shared/widgets/text_link.dart';
import 'package:cgpa_calculator/shared/widgets/ink_card.dart';
import 'package:cgpa_calculator/shared/widgets/icon_tile.dart';
import 'package:cgpa_calculator/shared/widgets/mini_chip.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/tokens.dart';
import 'package:cgpa_calculator/shared/widgets/count_badge.dart';
import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/grading/eval_import.dart';
import 'package:cgpa_calculator/core/models/offering.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/roles/claim_store.dart';
import 'package:cgpa_calculator/core/roles/maintain_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/mastercourselist.dart';
import 'package:cgpa_calculator/shared/widgets/app_card.dart';
import 'package:cgpa_calculator/shared/widgets/app_text_field.dart';
import 'package:cgpa_calculator/shared/widgets/page_header.dart';
import 'package:cgpa_calculator/core/professors/professor_store.dart';
import 'package:cgpa_calculator/core/resources/resource.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/reviews/own_reviews.dart';
import 'package:cgpa_calculator/shared/widgets/card_row.dart';
import 'package:cgpa_calculator/shared/widgets/dashed_outline.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cgpa_calculator/shared/debounce.dart';
import 'package:cgpa_calculator/shared/widgets/search_box.dart';
import 'package:cgpa_calculator/shared/widgets/sliver_row_group.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:cgpa_calculator/shared/widgets/icon_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

part 'maintain_dept_home.dart';
part 'maintain_courses.dart';
part 'maintain_upload.dart';
part 'maintain_cr_home.dart';

MaintainStore get _store => MaintainStore(roleStore!);

/// The term maintainers edit: the one running now.
String get maintainedTerm => currentTerm(DateTime.now());

/// [courseId]'s scheme as Firestore holds it now, for an editor that saves
/// the whole document: a cached copy could overwrite a newer save. The
/// cached copy when the read fails (offline).
Future<Offering?> freshOffering(
  String courseId,
  String campus,
  Offering? cached,
) => _store
    .offering(courseId, campus, maintainedTerm, fresh: true)
    .catchError((Object _) => cached);

/// [dept]'s courses on offer, by code (§4: electronics is one department).
List<Mastercourselist> deptCourses(String dept) =>
    catalog.master
        .where((m) => deptOf(m.id) == dept && !catalog.retired.contains(m.id))
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));

/// [deptCourses] after claims (B2): [dept] also manages the GEN courses it
/// claimed, and GEN loses them.
List<Mastercourselist> managedCourses(
  String dept,
  Map<String, CourseClaim> claims,
) =>
    catalog.master
        .where(
          (m) =>
              managingDept(m.id, claims) == dept &&
              !catalog.retired.contains(m.id),
        )
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));

/// GEN-prefix core courses of [dept]'s programmes nobody has claimed yet.
List<Mastercourselist> claimableCourses(
  String dept,
  Map<String, CourseClaim> claims,
) {
  final progs = departments[dept]?.programmes ?? const <String>[];
  final ids = {
    for (final c in [...catalog.chartOld, ...catalog.chartNew])
      if (progs.contains(c.discipline) &&
          c.elective.startsWith('CDC') &&
          deptOf(c.id) == genDept &&
          !claims.containsKey(c.id))
        c.id,
  };
  return [
    for (final m in catalog.master)
      if (ids.contains(m.id) && !catalog.retired.contains(m.id)) m,
  ]..sort((a, b) => a.id.compareTo(b.id));
}

/// The catalogue title of course [id], or an empty string when it isn't listed.
String courseTitle(String id) =>
    catalog.master.where((m) => m.id == id).firstOrNull?.title ?? '';

/// "4 components · 100% assigned", or "No scheme yet".
String schemeLine(Offering? o) {
  if (o == null || !o.hasScheme) return 'No scheme yet';
  final n = o.components.length;
  final sum = o.components.fold(0.0, (s, c) => s + c.weight);
  final total =
      o.weighted
          ? '${_n(sum)}% assigned'
          : '${_n(sum)} of ${_n(o.totalMarks)} marks';
  return '$n component${n == 1 ? '' : 's'} · $total';
}

String _n(double d) =>
    d == d.roundToDouble() ? '${d.toInt()}' : d.toStringAsFixed(1);

/// The programme a president was appointed for, when there is one.
String _scopeLabel(String campus, String dept) {
  // Display: the label of the grant's programme, no permission.
  final g =
      myRoles.value.presidencies
          .where((g) => g.campus == campus && g.scope == dept)
          .firstOrNull;
  return g?.scopeLabel ?? branchCode(dept);
}

/// A value that is only decoration on [DeptHome]: null when it can't load.
Future<T?> _maybe<T>(Future<T>? f) async {
  try {
    return await f;
  } catch (_) {
    return null;
  }
}

/// Everything [DeptHome] shows; null where a read was refused.
typedef DeptHomeData =
    ({
      Map<String, Offering> offerings,
      int? links,
      int? flagged,
      int? reported,
      int? profs,
      List<AuditEntry>? audit,
    });

/// What [DeptCourses] shows: offerings, CR emails by course, claims by course.
typedef DeptCoursesData =
    (Map<String, Offering>, Map<String, String>, Map<String, CourseClaim>);

/// Loads a president's department board and course list in the background,
/// so they open with data instead of a blank spinner (TM-16).
void prefetchDeptScreens(Iterable<Grant> presidencies) {
  for (final g in presidencies) {
    unawaited(
      prefetchLoaded(
        DeptHome.cacheKey(g.campus, g.scope),
        () => DeptHome.load(g.campus, g.scope),
      ),
    );
    unawaited(
      prefetchLoaded(
        DeptCourses.cacheKey(g.campus, g.scope),
        () => DeptCourses.load(g.campus, g.scope),
      ),
    );
    unawaited(DeptProfessors.prefetch(g.campus, g.scope));
  }
}

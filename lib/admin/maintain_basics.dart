import 'package:cgpa_calculator/core/catalog/catalog.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/roles/claim_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/mastercourselist.dart';

/// The term maintainers edit: the one running now.
String get maintainedTerm => currentTerm(DateTime.now());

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

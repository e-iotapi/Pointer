// Contains code from CGPA_Calculator by Srijen Raja (Apache License 2.0),
// modified by Siddharth Mishra. See NOTICE.
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/core/storage/course_order.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/course.dart';

/// Sorts [sitems] in place by sort order [cs].
void sort(List<Course> sitems, String cs) {
  if (cs == customSortKey) {
    final ordered = orderCourses(
      sitems,
      courseOrderFor(AppSettings.instance.sem),
    );
    sitems.setAll(0, ordered);
    return;
  }
  if (selectedprofile == 1) {
    if (cs == "Sort by Credits(Asc)") {
      sitems.sort((a, b) => a.credits.compareTo(b.credits));
    } else if (cs == "Sort by Credits(Des)") {
      sitems.sort((a, b) => b.credits.compareTo(a.credits));
    } else if (cs == "Sort by Grades(Des)") {
      sitems.sort((a, b) => b.grade1.compareTo(a.grade1));
    } else if (cs == "Sort by Grades(Asc)") {
      sitems.sort((a, b) => a.grade1.compareTo(b.grade1));
    }
  } else if (selectedprofile == 2) {
    if (cs == "Sort by Credits(Asc)") {
      sitems.sort((a, b) => a.credits.compareTo(b.credits));
    } else if (cs == "Sort by Credits(Des)") {
      sitems.sort((a, b) => b.credits.compareTo(a.credits));
    } else if (cs == "Sort by Grades(Des)") {
      sitems.sort((a, b) => b.grade2.compareTo(a.grade2));
    } else if (cs == "Sort by Grades(Asc)") {
      sitems.sort((a, b) => a.grade2.compareTo(b.grade2));
    }
  }
}

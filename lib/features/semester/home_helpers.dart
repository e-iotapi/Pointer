// Home's pure rules and dialogs, lifted out of lib/home_page.dart (a legacy
// file) so they can be tested without the whole screen.
import 'package:cgpa_calculator/core/grading/cgpa.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/shared/widgets/app_nav.dart';
import 'package:cgpa_calculator/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';

/// The courses Home lists for [sem]. Same discipline filter the GPA tallies
/// use (core/grading/cgpa.dart), so the list and SGPA/CGPA never disagree on
/// which courses count (BUG-40: a "--" course was hidden from the list but
/// still counted whenever "--" was the first half of the discipline).
List<Course> homeVisibleCourses(
  Iterable<Course> all, {
  required String sem,
  required String discipline,
}) =>
    all
        .where(
          (course) => course.sem == sem && inDiscipline(course, discipline),
        )
        .toList();

/// The nav entry for nav id [id]: 1..4 are the profiles, anything else More.
NavDestination homeNavDestination(
  int id, {
  required String profile1,
  required String profile2,
}) => switch (id) {
  1 => NavDestination(
    icon: Icons.home_outlined,
    label: profile1,
    tourId: 'nav.1',
  ),
  2 => NavDestination(
    icon: Icons.bar_chart_rounded,
    label: profile2,
    tourId: 'nav.2',
  ),
  3 => const NavDestination(
    icon: Icons.open_in_full_rounded,
    label: 'Compare',
    tourId: 'nav.3',
  ),
  4 => const NavDestination(
    icon: Icons.workspace_premium_outlined,
    label: 'Offshoot',
    tourId: 'nav.4',
  ),
  _ => const NavDestination(
    icon: Icons.more_horiz_rounded,
    label: 'More',
    tourId: 'nav.0',
  ),
};

/// The rows the semester image export draws: profile 1 shows grade1, any
/// other profile grade2.
List<Map<String, dynamic>> semesterExportRows(
  List<Course> courses, {
  required int profile,
}) => [
  for (final course in courses)
    {
      'credits': course.credits,
      'name': course.title,
      'grade': (profile == 1) ? course.grade1 : course.grade2,
    },
];

/// Compare's pair after showing [profile] in [slot]. Picking the profile the
/// other slot shows swaps the two.
({int a, int b}) updatedComparePair({
  required (int, int) current,
  required int slot,
  required int profile,
}) {
  final (a, b) = current;
  final other = slot == 0 ? b : a;
  return profile == other
      ? (a: b, b: a)
      : slot == 0
      ? (a: profile, b: b)
      : (a: a, b: profile);
}

/// Asks which profile an empty [targetProfile] starts as a copy of. Offers
/// every other non-empty profile; null for Start empty.
Future<int?> showCopyProfileDialog(
  BuildContext context, {
  required int targetProfile,
  required List<String> names,
  required int count,
  required bool Function(int id) isEmpty,
}) => showDialog<int>(
  context: context,
  builder:
      (c) => AppDialog(
        title: 'Start ${names[targetProfile - 1]} from…',
        body:
            'It has no grades yet. Copy another profile\'s grades, in every '
            'semester, as a starting point?',
        actions: [
          DialogAction('Start empty', onTap: () => Navigator.pop(c)),
          for (var id = 1; id <= count; id++)
            if (id != targetProfile && !isEmpty(id))
              DialogAction(names[id - 1], onTap: () => Navigator.pop(c, id)),
        ],
      ),
);

/// Asks before clearing every grade in the semester. True for Clear.
Future<bool> confirmClearSemesterDialog(BuildContext context) => confirmDialog(
  context,
  title: 'Clear grades?',
  body: 'Every grade in this semester is cleared. The courses stay.',
  action: 'Clear',
  danger: true,
);

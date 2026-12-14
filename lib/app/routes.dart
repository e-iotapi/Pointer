import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Paths of the screens that exist today (docs/topics/05_ui_and_routing.md), relative
/// to the `/calculator/` base href.
abstract final class Routes {
  static const home = '/';

  /// The tabs' own paths, so each can be bookmarked (owner, 2026-10-06).
  static const tabs = [
    ('/home', 1),
    ('/expected', 2),
    ('/compare', 3),
    ('/offshoot', 4),
  ];

  /// The path of home profile [profile] (1 Actual … 4 Offshoot).
  static String tab(int profile) =>
      tabs.firstWhere((t) => t.$2 == profile, orElse: () => tabs.first).$1;

  static const stats = '/stats';
  static const erpImport = '/import';
  static const calendar = '/calendar';
  static const settings = '/settings';
  static const more = '/more';
  static const resources = '/more/resources';
  static String resourceDegree(String code) =>
      '/more/resources/${Uri.encodeComponent(code)}';
  static const resourceCourses = '/more/resources/courses';
  static const resourceBookmarks = '/more/resources/bookmarked';
  static String resourceCourse(String id) =>
      '/more/resources/${Uri.encodeComponent(id)}';
  static const reviews = '/more/reviews';
  static const compulsoryReviews = '/more/reviews/compulsory';
  static const representatives = '/more/representatives';
  static const leaderboard = '/more/leaderboard';
  static const contribute = '/more/contribute';
  static const contributeApply = '/more/contribute/apply';
  static const contributeAdd = '/more/contribute/add';
  static const contributeAddCourse = '/more/contribute/add?course=1';
  static String contributeEdit(String id) =>
      '/more/contribute/edit/${Uri.encodeComponent(id)}';
  static String courseReviews(String id, {String? professor}) =>
      '/more/reviews/${Uri.encodeComponent(id)}'
      '${professor == null ? '' : '?professor=${Uri.encodeQueryComponent(professor)}'}';
  static String professorReviews(String id) =>
      '/more/reviews/professor/${Uri.encodeComponent(id)}';
  static String course(String id) => '/course/${Uri.encodeComponent(id)}';
  static const roles = '/roles';
  static const previewCampus = '/campus';
  static const welcome = '/welcome';
  static const ownerSetup = '/setup/owner';

  // Owners and admins; roster, audit and professor merge also presidents.
  static const admin = '/admin';
  static const adminPeople = '/admin/people';
  static const adminGrant = '/admin/grant';
  static const adminOwners = '/admin/owners';
  static const adminTerms = '/admin/terms';
  static const adminRoles = '/admin/roles';
  static String adminRole(String id) => '/admin/roles/${Uri.encodeComponent(id)}';
  static const adminContact = '/admin/contact';
  static const adminAudit = '/admin/audit';
  static const adminRoster = '/admin/roster';
  static const adminVolunteers = '/admin/roster/volunteers';
  static const adminPublish = '/admin/publish';
  static const adminAnalytics = '/admin/analytics';
  static const adminMerge = '/admin/professors/merge';
  static const adminContributors = '/admin/contributors';
  static const adminContribApplications = '/admin/contributors/applications';
  static const adminContribLinks = '/admin/contributors/links';
  static const adminContribList = '/admin/contributors/list';
  static const adminContribLog = '/admin/contributors/log';
  static const adminCourseTools = '/admin/course-tools';
  static const adminReviews = '/admin/reviews';
  // Pages the two tools hubs open, for one campus (query `campus`).
  static String courseToolsDept(String campus) =>
      '/admin/course-tools/department?campus=$campus';
  static String courseToolsCourse(String campus) =>
      '/admin/course-tools/course?campus=$campus';
  static String courseToolsMerge(String campus) =>
      '/admin/course-tools/merge?campus=$campus';
  static String courseToolsUpload(String campus) =>
      '/admin/course-tools/upload?campus=$campus';
  static String reviewsDept(String campus) =>
      '/admin/reviews/department?campus=$campus';
  static String reviewsGate(String campus) =>
      '/admin/reviews/gate?campus=$campus';
  static const adminTimetable = '/admin/timetable';
  static String adminTimetableView(String campus, String sem, {bool live = false}) =>
      '/admin/timetable/view?campus=$campus&sem=$sem${live ? '&live=1' : ''}';
  static String adminTimetableEdit(String campus, String sem) =>
      '/admin/timetable/edit?campus=$campus&sem=$sem';
  static String adminTimetableUpload(String campus) =>
      '/admin/timetable/upload?campus=$campus';
  static const pastSemesters = '/more/semesters';
  static String pastSemester(String campus, String sem) =>
      '/more/semesters/view?campus=$campus&sem=$sem';
  static const openAs = '/admin/open-as';
  static const openAsDept = '/admin/open-as/department';
  static const openAsCourse = '/admin/open-as/course';
  static const openAsRole = '/admin/open-as/role';

  // Presidents and CRs: the scope is in the path (§16.1).
  static String dept(String campus, String dept) => '/maintain/$campus/$dept';
  static String deptCourses(String campus, String dept) =>
      '/maintain/$campus/$dept/courses';
  static String deptProfessors(String campus, String dept) =>
      '/maintain/$campus/$dept/professors';
  static String deptProfessorsAdd(String campus, String dept) =>
      '/maintain/$campus/$dept/professors/add';
  static String deptProfessorsMerge(String campus, String dept) =>
      '/maintain/$campus/$dept/professors/merge';
  static String deptResourcesBulk(String campus, String dept) =>
      '/maintain/$campus/$dept/resources/bulk';
  static String deptResources(String campus, String dept) =>
      '/maintain/$campus/$dept/resources';
  static String deptReviews(String campus, String dept) =>
      '/maintain/$campus/$dept/reviews';
  static String deptSuccession(String campus, String dept) =>
      '/maintain/$campus/$dept/succession';
  static String deptSuccessionConfirm(
    String campus,
    String dept,
    String to, {
    String? secretary,
  }) =>
      '/maintain/$campus/$dept/succession/confirm?to=${Uri.encodeQueryComponent(to)}'
      '${secretary == null ? '' : '&sec=${Uri.encodeQueryComponent(secretary)}'}';
  static String crCourse(String campus, String courseId) =>
      '/maintain/$campus/course/${Uri.encodeComponent(courseId)}';
}

/// A page built for a location when no router is above (widget tests pump
/// screens bare). Temporary: W4's module routes replace this registry.
typedef BarePage = Widget Function(Uri uri, Object? extra);

final _bare = <String, BarePage>{};

/// What an unregistered location shows; `registerModules` sets
/// `NotFoundPage` (it imports this file, so this file cannot import it).
Widget Function() bareNotFound = () => const SizedBox.shrink();

/// Registers [b] for [pattern] (`/more/resources/:id`: a `:name` segment
/// matches any one segment).
void registerBarePage(String pattern, BarePage b) => _bare[pattern] = b;

/// The page for [location] ([extra] as `openRoute` was given it): the
/// registered pattern with the most fixed segments that matches, else
/// [bareNotFound].
Widget barePage(String location, [Object? extra]) {
  final uri = Uri.parse(location);
  final want = uri.pathSegments;
  BarePage? best;
  var bestFixed = -1;
  for (final e in _bare.entries) {
    final have = Uri.parse(e.key).pathSegments;
    if (have.length != want.length) continue;
    var fixed = 0, ok = true;
    for (var i = 0; i < have.length && ok; i++) {
      if (have[i].startsWith(':')) continue;
      ok = have[i] == want[i];
      fixed++;
    }
    if (ok && fixed > bestFixed) {
      best = e.value;
      bestFixed = fixed;
    }
  }
  return best == null ? bareNotFound() : best(uri, extra);
}

/// Opens [location] above the current screen and completes when it closes.
/// Without a router above (widget tests pump screens bare) it pushes [page]
/// if given, else the page registered for [location] (`registerModules`).
Future<void> openRoute(
  BuildContext context,
  String location, [
  Widget Function()? page,
  Object? extra,
]) async {
  if (GoRouter.maybeOf(context) != null) {
    await context.push(location, extra: extra);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => page == null ? barePage(location, extra) : page(),
    ),
  );
}

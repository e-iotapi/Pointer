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
  static const adminApprovals = '/admin/approvals';
  static const adminCourseTools = '/admin/course-tools';
  static const adminReviews = '/admin/reviews';
  static const adminTimetable = '/admin/timetable';
  static String adminTimetableView(String campus, String sem, {bool live = false}) =>
      '/admin/timetable/view?campus=$campus&sem=$sem${live ? '&live=1' : ''}';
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
  static String deptResources(String campus, String dept) =>
      '/maintain/$campus/$dept/resources';
  static String deptApprovals(String campus, String dept) =>
      '/maintain/$campus/$dept/approvals';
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

/// Opens [location] above the current screen and completes when it closes.
/// Without a router above (widget tests pump screens bare) it pushes [page].
Future<void> openRoute(
  BuildContext context,
  String location,
  Widget Function() page, {
  Object? extra,
}) async {
  if (GoRouter.maybeOf(context) != null) {
    await context.push(location, extra: extra);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page()));
}

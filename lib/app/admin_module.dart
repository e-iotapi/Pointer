import 'package:cgpa_calculator/admin/admin.dart' deferred as admin;
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/role_paths.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/analytics/analytics_store.dart';
import 'package:cgpa_calculator/core/contrib/contribute_state.dart';
import 'package:cgpa_calculator/core/heads/paths.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/resources/resource_access.dart';
import 'package:cgpa_calculator/core/reviews/gate_state.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/maintain_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/storage/view_campus.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The admin screens (`/admin/**`, `/maintain/**`). They live in a deferred
/// library, which cannot supply a route list at startup, so the module is in
/// the app layer and the library loads on first visit.
final adminModule = FeatureModule(
  id: 'admin',
  lib: _adminLib,
  dataJobs: _jobs,
  // Open as (the Controls entry; roles' page is Working as).
  bare: {Routes.openAs: (_, _) => _deferred(() => admin.OpenAsPage())},
  routes: [
      GoRoute(
        path: 'admin',
        redirect: (_, _) => _staff() ? null : Routes.home,
        builder: (_, _) => _deferred(() => admin.AdminHome()),
        routes: [
          _admin('people', () => admin.AdminPeople(), appointCaps),
          _admin(
            'grant',
            () => admin.AdminGrant(),
            appointCaps,
          ),
          _admin(
            'owners',
            () => admin.OwnersPage(),
            Capability.addRemoveOwners,
          ),
          _admin('analytics', () => admin.SiteAnalytics(), Capability.publish),
          // Grant terms moved into Roles (B10).
          GoRoute(path: 'terms', redirect: (_, _) => Routes.adminRoles),
          _admin(
            'roles',
            () => admin.RolesPage(),
            rolesCaps,
            // The parent's gate also guards `roles/:id`.
            routes: [
              GoRoute(
                path: ':id',
                builder:
                    (_, s) => _deferred(
                      () => admin.RoleEditor(id: s.pathParameters['id']!),
                    ),
              ),
            ],
          ),
          _admin(
            'contact',
            () => admin.PublicContactPage(),
            Capability.publicContact,
          ),
          _admin(
            'audit',
            () => admin.AuditLogPage(),
            Capability.readAuditAndRoster,
          ),
          _admin(
            'roster/volunteers',
            () => admin.RosterPage(
              initialVolunteers: true,
              volunteersTab:
                  (c, onChanged) =>
                      admin.VolunteersTab(campus: c, onChanged: onChanged),
            ),
            Capability.readAuditAndRoster,
          ),
          _admin(
            'roster',
            () => admin.RosterPage(
              volunteersTab:
                  (c, onChanged) =>
                      admin.VolunteersTab(campus: c, onChanged: onChanged),
            ),
            Capability.readAuditAndRoster,
          ),
          _admin(
            'open-as/department',
            () => admin.ViewAsDeptPage(),
            Capability.openAs,
          ),
          _admin(
            'open-as/course',
            () => admin.ViewAsCoursePage(),
            Capability.openAs,
          ),
          _admin(
            'open-as/role',
            () => admin.ViewAsRolePage(),
            Capability.openAs,
          ),
          _admin('open-as', () => admin.OpenAsPage(), Capability.openAs),
          _admin('publish', () => admin.PublishPage(), Capability.publish),
          _admin(
            'notices',
            () => admin.AdminNoticesPage(),
            Capability.postNotices,
          ),
          // The old path stays for saved links and the stable app's.
          _admin(
            'approvals',
            () => admin.ApplicationsPage(),
            Capability.approveContributors,
          ),
          _admin(
            'contributors',
            () => admin.ContributorsPage(),
            Capability.approveContributors,
            routes: [
              GoRoute(
                path: 'applications',
                builder: (_, _) => _deferred(() => admin.ApplicationsPage()),
              ),
              GoRoute(
                path: 'links',
                builder: (_, _) => _deferred(() => admin.ContribLinksPage()),
              ),
              GoRoute(
                path: 'list',
                builder: (_, _) => _deferred(() => admin.ContribListPage()),
              ),
              GoRoute(
                path: 'log',
                builder: (_, _) => _deferred(() => admin.ContribLogPage()),
              ),
            ],
          ),
          _admin(
            'course-tools',
            () => admin.CourseToolsPage(),
            courseToolsCaps,
            // The pages the hub opens: the parent's gate, then each page's
            // own row, as CourseToolsPage shows it.
            routes: [
              _toolPage(
                'department',
                (c) => admin.ViewAsDeptPage(tools: true, campus: c),
                // A CR's course-only reach does not open a department.
                allow:
                    () => courseToolsDeptCaps.any(
                      (x) =>
                          myRoles.value.reach(x).any((r) => r.course == null),
                    ),
              ),
              _toolPage(
                'course',
                (c) => admin.ViewAsCoursePage(tools: true, campus: c),
                allow: () => anyOf(courseToolsCourseCaps),
              ),
              _toolPage(
                'merge',
                (c) => admin.ProfessorMerge(campus: c),
                allow: () => anyOf(const [Capability.mergeProfessors]),
              ),
              _toolPage(
                'upload',
                (c) => admin.BulkUploadDropPage(campus: c),
                allow: () => anyOf(const [Capability.bulkUpload]),
              ),
              _toolPage(
                'claim',
                (c) => admin.ClaimCoursePage(campus: c),
                allow: () => anyOf(const [Capability.claimElectives]),
              ),
            ],
          ),
          _admin(
            'reviews',
            () => admin.ReviewsToolsPage(),
            reviewsCaps,
            routes: [
              _toolPage(
                'department',
                (c) =>
                    admin.ViewAsDeptPage(tools: true, reviews: true, campus: c),
                allow: () => anyOf(const [Capability.moderateReviews]),
              ),
              _toolPage(
                'gate',
                (c) => admin.GateSwitchPage(campus: c),
                allow: () => anyOf(const [Capability.reviewGateSwitch]),
              ),
            ],
          ),
          _admin(
            'timetable',
            () => admin.TimetableHome(
              campus: admin.firstReachedCampus(const [
                Capability.publishTimetable,
              ]),
            ),
            Capability.publishTimetable,
            routes: [
              GoRoute(
                path: 'view',
                builder:
                    (_, s) => _deferred(
                      () => admin.TimetableViewPage(
                        campus: _timetableCampus(s),
                        sem: s.uri.queryParameters['sem'] ?? '',
                        live: s.uri.queryParameters['live'] == '1',
                      ),
                    ),
              ),
              GoRoute(
                path: 'edit',
                redirect: _mayPublishCampus,
                builder:
                    (_, s) => _deferred(
                      () => admin.TimetableEdit(
                        campus: _timetableCampus(s),
                        sem: s.uri.queryParameters['sem'] ?? '',
                      ),
                    ),
              ),
              GoRoute(
                path: 'upload',
                redirect: _mayPublishCampus,
                builder:
                    (_, s) => _deferred(
                      () => admin.TimetableUpload(
                        campus: _timetableCampus(s),
                      ),
                    ),
              ),
            ],
          ),
          _admin(
            'professors/merge',
            () => admin.ProfessorMerge(),
            Capability.mergeProfessors,
          ),
        ],
      ),
      // Presidents and CRs (§13): the scope is in the path. The course route
      // comes first, so "course" is never read as a department.
      GoRoute(
        path: 'maintain/:campus/course/:courseId',
        redirect: (_, s) => _mayMaintain(s, course: true) ? null : Routes.home,
        builder:
            (_, s) => _deferred(
              () => admin.CrHome(
                campus: s.pathParameters['campus']!,
                courseId: s.pathParameters['courseId']!,
              ),
            ),
      ),
      GoRoute(
        path: 'maintain/:campus/:dept',
        redirect: (_, s) => _mayMaintain(s) ? null : Routes.home,
        builder:
            (_, s) => _deferred(
              () => admin.DeptHome(
                campus: s.pathParameters['campus']!,
                dept: s.pathParameters['dept']!,
                hideReviews: s.uri.queryParameters['tools'] == '1',
              ),
            ),
        routes: [
          GoRoute(
            path: 'approvals',
            redirect:
                (_, s) =>
                    _mayDeptSub(s, const [Capability.approveContributors])
                        ? null
                        : Routes.home,
            builder:
                (_, s) => _deferred(
                  () => admin.ApplicationsPage(
                    campus: s.pathParameters['campus']!,
                    dept: s.pathParameters['dept']!,
                  ),
                ),
          ),
          GoRoute(
            path: 'professors',
            redirect:
                (_, s) =>
                    _mayDeptSub(s, const [
                          Capability.professors,
                          Capability.mergeProfessors,
                        ])
                        ? null
                        : Routes.home,
            builder:
                (_, s) => _deferred(
                  () => admin.DeptProfessors(
                    campus: s.pathParameters['campus']!,
                    dept: s.pathParameters['dept']!,
                  ),
                ),
            routes: [
              GoRoute(
                path: 'merge',
                redirect:
                    (_, s) =>
                        _mayDeptSub(s, const [Capability.mergeProfessors])
                            ? null
                            : Routes.home,
                builder:
                    (_, s) => _deferred(
                      () => admin.ProfessorMerge(
                        campus: s.pathParameters['campus']!,
                        dept: s.pathParameters['dept']!,
                      ),
                    ),
              ),
              GoRoute(
                path: 'add',
                redirect:
                    (_, s) =>
                        _mayDeptSub(s, const [Capability.professors])
                            ? null
                            : Routes.home,
                builder:
                    (_, s) => _deferred(
                      () => admin.ProfessorAdd(
                        campus: s.pathParameters['campus']!,
                        dept: s.pathParameters['dept']!,
                        initial: s.uri.queryParameters['name'] ?? '',
                      ),
                    ),
              ),
            ],
          ),
          GoRoute(
            path: 'succession',
            redirect: (_, s) => _maySuccession(s) ? null : Routes.home,
            builder:
                (_, s) => _deferred(
                  () => admin.Succession(
                    campus: s.pathParameters['campus']!,
                    dept: s.pathParameters['dept']!,
                  ),
                ),
            routes: [
              GoRoute(
                path: 'confirm',
                redirect: (_, s) => _maySuccession(s) ? null : Routes.home,
                builder:
                    (_, s) => _deferred(
                      () => admin.SuccessionConfirm(
                        campus: s.pathParameters['campus']!,
                        dept: s.pathParameters['dept']!,
                        to: s.uri.queryParameters['to'] ?? '',
                        secretary: s.uri.queryParameters['sec'],
                      ),
                    ),
              ),
            ],
          ),
          GoRoute(
            path: 'reviews',
            redirect:
                (_, s) =>
                    _mayDeptSub(s, const [Capability.moderateReviews])
                        ? null
                        : Routes.home,
            builder:
                (_, s) => _deferred(
                  () => admin.DeptReviews(
                    campus: s.pathParameters['campus']!,
                    dept: s.pathParameters['dept']!,
                  ),
                ),
          ),
          GoRoute(
            path: 'resources',
            redirect:
                (_, s) =>
                    _mayDeptSub(s, const [Capability.departmentResources])
                        ? null
                        : Routes.home,
            builder:
                (_, s) => _deferred(
                  () => admin.DeptResources(
                    campus: s.pathParameters['campus']!,
                    dept: s.pathParameters['dept']!,
                  ),
                ),
            routes: [
              GoRoute(
                path: 'bulk',
                redirect:
                    (_, s) =>
                        _mayDeptSub(s, const [Capability.departmentResources])
                            ? null
                            : Routes.home,
                builder:
                    (_, s) => _deferred(
                      () => admin.BulkResourcesPage(
                        campus: s.pathParameters['campus']!,
                        dept: s.pathParameters['dept']!,
                      ),
                    ),
              ),
            ],
          ),
          GoRoute(
            path: 'courses',
            redirect:
                (_, s) =>
                    _mayDeptSub(s, const [
                          Capability.courseStructures,
                          Capability.bulkUpload,
                          Capability.degreeRequirements,
                        ])
                        ? null
                        : Routes.home,
            builder:
                (_, s) => _deferred(
                  () => admin.DeptCourses(
                    campus: s.pathParameters['campus']!,
                    dept: s.pathParameters['dept']!,
                  ),
                ),
          ),
        ],
      ),
  ],
);

/// The department screen (presidents, custom holders) and the course screen
/// (CRs, custom holders) open to anyone who may do one of their rows on that
/// campus and scope. Campus-wide `readAuditAndRoster` and cross-campus
/// `approveContributors` must not widen a president into another department or
/// an admin into another campus (Decision 11).
bool _mayMaintain(GoRouterState s, {bool course = false}) {
  final campus = s.pathParameters['campus'];
  final scope = s.pathParameters[course ? 'courseId' : 'dept'];
  final r = myRoles.value;
  if (course) {
    return courseToolsCourseCaps.any(
      (c) => r.may(c, campus: campus, scope: scope),
    );
  }
  if (r.owner) return true;
  if (deptHomeCaps
      .where(
        (c) =>
            c != Capability.readAuditAndRoster &&
            c != Capability.approveContributors,
      )
      .any((c) => r.may(c, campus: campus, scope: scope))) {
    return true;
  }
  if (r.presidencies.any((g) => g.campus == campus && g.scope == scope) &&
      r.may(Capability.approveContributors, campus: campus, scope: scope)) {
    return true;
  }
  final custom = r.custom;
  if (custom != null &&
      custom.liveAt(DateTime.now()) &&
      isStudentAddress(r.email) &&
      campus == campusOfAddress(r.email)) {
    final def = r.roleDefs[custom.roleId ?? ''];
    if (def != null &&
        (def.campus == 'all' || def.campus == campus) &&
        (def.dept == 'all' || def.dept == scope) &&
        def.caps.any(
          (c) => deptHomeCaps.contains(c) && !customExcluded.contains(c),
        )) {
      return true;
    }
  }
  return false;
}

/// Guards each sub-route under `/maintain/:campus/:dept` with its own rows.
/// Cross-campus `approveContributors` stays on Controls › Contributors.
bool _mayDeptSub(GoRouterState s, Iterable<Capability> caps) {
  final campus = s.pathParameters['campus'];
  final dept = s.pathParameters['dept'];
  final r = myRoles.value;
  if (r.owner) return true;
  return caps.any((c) {
    if (c == Capability.approveContributors &&
        campus != campusOfAddress(r.email)) {
      return false;
    }
    return r.may(c, campus: campus, scope: dept);
  });
}

/// Only a non-secretary president of `(campus, dept)`, an own-campus admin, or
/// an owner — and never the Electives (`GEN`) pseudo-department — opens
/// handover/succession.
bool _maySuccession(GoRouterState s) {
  final campus = s.pathParameters['campus'];
  final dept = s.pathParameters['dept'];
  if (dept == genDept) return false;
  final r = myRoles.value;
  return r.owner ||
      (r.admin && campus == campusOfAddress(r.email)) ||
      r.presidencies.any(
        (g) => g.campus == campus && g.scope == dept && !g.secretary,
      );
}

/// Controls opens for anyone who reaches a row behind one of its tiles.
bool _staff() => myRoles.value.reachesControls;

/// An admin screen behind [caps] (a [Capability] or a list, any of which
/// opens it), whatever role grants the row.
GoRoute _admin(
  String path,
  Widget Function() page,
  Object caps, {
  List<RouteBase> routes = const [],
}) => GoRoute(
  path: path,
  routes: routes,
  redirect:
      (_, _) =>
          _staff() &&
                  anyOf(
                    caps is Capability ? [caps] : caps as Iterable<Capability>,
                  )
              ? null
              : Routes.home,
  builder: (_, _) => _deferred(page),
);

/// The campus query param, defaulting synchronously (without touching the
/// deferred admin library) to the caller's reached timetable campus.
String _timetableCampus(GoRouterState s) =>
    s.uri.queryParameters['campus'] ??
    myRoles.value
        .reach(Capability.publishTimetable)
        .where((r) => r.campus != 'all')
        .firstOrNull
        ?.campus ??
    viewCampus() ??
    'goa';

/// The timetable edit and upload links: a stale campus, or no right to publish there, goes Home.
String? _mayPublishCampus(BuildContext _, GoRouterState s) {
  final c = _timetableCampus(s);
  return campusNames.containsKey(c) &&
          myRoles.value.may(Capability.publishTimetable, campus: c)
      ? null
      : Routes.home;
}

/// A page a tools hub opens for one campus (`?campus=`). A campus that is
/// not one of ours (a stale link) goes Home; no `campus` means the viewed one.
/// [allow], when given, must also hold (the hub row that opens the page).
GoRoute _toolPage(
  String path,
  Widget Function(String campus) page, {
  bool Function()? allow,
}) => GoRoute(
  path: path,
  redirect: (_, s) {
    final c = s.uri.queryParameters['campus'];
    if (allow != null && !allow()) return Routes.home;
    return c != null && !campusNames.containsKey(c) ? Routes.home : null;
  },
  builder:
      (_, s) => _deferred(
        () => page(s.uri.queryParameters['campus'] ?? viewCampus() ?? 'goa'),
      ),
);

/// Admin screens live in a deferred library (§13): loaded on first visit.
Widget _deferred(Widget Function() page) => _adminLib.page(page);

/// Loads the admin library; a failed load is not kept, so the next visit
/// (or Retry) loads again.
final _adminLib = DeferredLib(() => admin.loadLibrary());

@visibleForTesting
Future<void> loadAdmin() => _adminLib.load();

/// For a department president: loads the admin code and their board's data
/// in the background, so the department pages open with data (TM-16). A
/// warm-up of their own grants' boards, not a permission check.
Future<void> prefetchPresidentPages() async {
  final presidencies = myRoles.value.presidencies;
  if (presidencies.isEmpty) return;
  await loadAdmin();
  admin.prefetchDeptScreens(presidencies);
}

/// Level 4: what each place the person reaches will open. Every job is
/// empty unless a grant gives reach (the president job returns at once for
/// anyone with no department grant, and loads the admin code only for one).
List<DataJob> _jobs(DataCtx c) {
  final me = c.me, campus = c.campus, roles = c.roles;
  final store = resourceStore;
  return [
    DataJob('admin:president', 4, prefetchPresidentPages),
    // Warm what each place I reach will open (a reach entry per place).
    for (final x in {
      for (final r in me.reach(Capability.reviewGateSwitch))
        if (r.campus != 'all') r.campus,
    })
      DataJob(
        'admin:gate:$x',
        4,
        () => gateInfo(x),
        markerPath: Paths.reviewGate,
      ),
    if (me.reach(Capability.reviewGateSwitch).any((x) => x.campus == 'all'))
      DataJob(
        'admin:gate:$campus',
        4,
        () => gateInfo(campus),
        markerPath: Paths.reviewGate,
      ),
    // The approvals queue of each department I approve for.
    if (contributorStore case final cs?)
      for (final x in me.reach(Capability.approveContributors))
        if (x.campus != 'all' && x.dept != null && x.dept != 'all') ...[
          if (store case final rs?)
            DataJob(
              'admin:pending:${x.campus}:${x.dept}',
              4,
              () => rs.pending(x.campus, x.dept!),
              markerPath: Paths.pending(x.dept!),
            ),
          DataJob(
            'admin:requests:${x.campus}:${x.dept}',
            4,
            () => cs.requests(x.campus, x.dept!),
            markerPath: Paths.contribRequests(x.dept!),
          ),
        ],
    for (final x in me.reach(Capability.averages))
      if (x.course case final course?)
        DataJob(
          'admin:offering:$course',
          4,
          () => MaintainStore(roles).offering(course, campus, c.term),
        ),
    if (me.reach(Capability.readAuditAndRoster).any((x) => x.campus == 'all'))
      DataJob('admin:roster', 4, roles.roster, markerPath: Paths.staff),
    if (me.reach(Capability.addRemoveOwners).isNotEmpty)
      DataJob('admin:owners', 4, roles.owners, markerPath: Paths.owners),
    if (me.reach(Capability.grantTermsCrPresident).isNotEmpty)
      DataJob('admin:terms', 4, roles.terms, markerPath: Paths.terms),
    if (me.reach(Capability.publish).isNotEmpty) ...[
      DataJob('admin:analytics:counts', 4, AnalyticsStore(roles.db).counts),
      DataJob('admin:analytics:days', 4, () => AnalyticsStore(roles.db).days(30)),
    ],
  ];
}

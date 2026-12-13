import 'package:cgpa_calculator/admin/admin.dart' deferred as admin;
import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/role_paths.dart';
import 'package:cgpa_calculator/app/routes.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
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
  prefetch: prefetchPresidentPages,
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
            presidents: true,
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
            const [
              Capability.manageRoles,
              Capability.grantTermsCrPresident,
              Capability.grantTermsAdmin,
            ],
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
            presidents: true,
          ),
          _admin(
            'roster/volunteers',
            () => admin.RosterPage(
              initialVolunteers: true,
              volunteersTab: (c) => admin.VolunteersTab(campus: c),
            ),
            Capability.readAuditAndRoster,
            presidents: true,
          ),
          _admin(
            'roster',
            () => admin.RosterPage(
              volunteersTab: (c) => admin.VolunteersTab(campus: c),
            ),
            Capability.readAuditAndRoster,
            presidents: true,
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
            presidents: true,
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
            // The pages the hub opens; the parent's gate guards them.
            routes: [
              _toolPage(
                'department',
                (c) => admin.ViewAsDeptPage(tools: true, campus: c),
              ),
              _toolPage(
                'course',
                (c) => admin.ViewAsCoursePage(tools: true, campus: c),
              ),
              _toolPage('merge', (c) => admin.ProfessorMerge(campus: c)),
              _toolPage('upload', (c) => admin.BulkUploadDropPage(campus: c)),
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
              ),
              _toolPage('gate', (c) => admin.GateSwitchPage(campus: c)),
            ],
          ),
          _admin(
            'timetable',
            () => admin.TimetableHome(campus: viewCampus() ?? 'goa'),
            Capability.publishTimetable,
            routes: [
              GoRoute(
                path: 'view',
                builder:
                    (_, s) => _deferred(
                      () => admin.TimetableViewPage(
                        campus: s.uri.queryParameters['campus'] ?? 'goa',
                        sem: s.uri.queryParameters['sem'] ?? '',
                        live: s.uri.queryParameters['live'] == '1',
                      ),
                    ),
              ),
            ],
          ),
          _admin(
            'professors/merge',
            () => admin.ProfessorMerge(),
            Capability.mergeProfessors,
            presidents: true,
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
/// campus and scope.
bool _mayMaintain(GoRouterState s, {bool course = false}) {
  final campus = s.pathParameters['campus'];
  final scope = s.pathParameters[course ? 'courseId' : 'dept'];
  return (course ? _courseScreenCaps : _deptScreenCaps).any(
    (c) => myRoles.value.may(c, campus: campus, scope: scope),
  );
}

const _deptScreenCaps = [
  Capability.bulkUpload,
  Capability.degreeRequirements,
  Capability.departmentResources,
  Capability.professors,
  Capability.moderateReviews,
  Capability.approveContributors,
];
const _courseScreenCaps = [
  Capability.courseStructures,
  Capability.averages,
  Capability.courseResources,
];

/// Controls opens for an owner, an admin, a custom holder or a president
/// (display of the role itself, no row to ask: the screens inside ask).
bool _staff() =>
    myRoles.value.reachesAdmin || myRoles.value.presidencies.isNotEmpty;

/// An admin screen behind [caps]: one row, or a list of which any opens it.
/// An admin-level route: owners, admins and custom holders, gated by [caps]
/// (a [Capability] or a list). Built-in presidents keep exactly today's
/// Controls access (docs/topics/03_roles_and_rules.md): only routes marked
/// [presidents] let them in, still gated by [caps].
GoRoute _admin(
  String path,
  Widget Function() page,
  Object caps, {
  bool presidents = false,
  List<RouteBase> routes = const [],
}) => GoRoute(
  path: path,
  routes: routes,
  redirect:
      (_, _) =>
          (presidents ? _staff() : myRoles.value.reachesAdmin) &&
                  anyOf(
                    caps is Capability ? [caps] : caps as Iterable<Capability>,
                  )
              ? null
              : Routes.home,
  builder: (_, _) => _deferred(page),
);

/// A page a tools hub opens for one campus (`?campus=`). A campus that is
/// not one of ours (a stale link) goes Home; no `campus` means the viewed one.
GoRoute _toolPage(String path, Widget Function(String campus) page) => GoRoute(
  path: path,
  redirect: (_, s) {
    final c = s.uri.queryParameters['campus'];
    return c != null && !campusNames.containsKey(c) ? Routes.home : null;
  },
  builder:
      (_, s) => _deferred(
        () => page(s.uri.queryParameters['campus'] ?? viewCampus() ?? 'goa'),
      ),
);

/// Admin screens live in a deferred library (§13): loaded on first visit.
Widget _deferred(Widget Function() page) =>
    DeferredPage(load: loadAdmin(), loaded: _adminReady, page: page);
Future<void>? _adminLoad;
bool _adminReady = false;

/// Loads the admin library; a failed load is not kept, so the next visit
/// retries.
@visibleForTesting
Future<void> Function() adminLoader = () => admin.loadLibrary();

@visibleForTesting
Future<void> loadAdmin() =>
    _adminLoad ??= adminLoader().then(
      (_) => _adminReady = true,
      onError: (Object e) {
        _adminLoad = null;
        throw e;
      },
    );

/// For a department president: loads the admin code and their board's data
/// in the background, so the department pages open with data (TM-16). A
/// warm-up of their own grants' boards, not a permission check.
Future<void> prefetchPresidentPages() async {
  final presidencies = myRoles.value.presidencies;
  if (presidencies.isEmpty) return;
  await loadAdmin();
  admin.prefetchDeptScreens(presidencies);
}

/// Shows [page] once the deferred library behind [load] has loaded.
class DeferredPage extends StatelessWidget {
  const DeferredPage({
    super.key,
    required this.load,
    required this.page,
    this.loaded = false,
  });

  /// True once [load] has completed: [page] then draws in the first frame
  /// (a FutureBuilder on a done future still shows one waiting frame).
  final bool loaded;

  /// Completes when the library is loaded.
  final Future<void> load;

  /// Builds the page; called only after [load] completes.
  final Widget Function() page;

  @override
  Widget build(BuildContext context) =>
      loaded
          ? page()
          : FutureBuilder(
            future: load,
            builder:
                (context, s) =>
                    s.connectionState == ConnectionState.done
                        ? page()
                        : const Scaffold(
                          body: Center(child: CircularProgressIndicator()),
                        ),
          );
}

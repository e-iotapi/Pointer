// The journey harness: the real app (every route of lib/app/router.dart,
// its redirects, the real screens) over an isolated temp Hive dir filled by
// fillDevice() and a RecordingFirestore filled by seedFirestore(), driven
// by taps and typing like a person. Each step settles, then fails on any
// layout error, uncaught exception or structural ui_checks issue (dead
// button, overlap, off-edge text; no pixels are written). Any failure
// writes build/qa/journeys/failures/<flow>.json and prints a classified
// report before the test fails (docs/topics/07_testing_and_tooling.md).
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/app/role_paths.dart';
import 'package:cgpa_calculator/app/router.dart';
import 'package:cgpa_calculator/app/router_ref.dart';
import 'package:cgpa_calculator/core/catalog/official.dart';
import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/core/prefs/prefs_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/settings/home_state.dart';
import 'package:cgpa_calculator/core/storage/cache_boxes.dart';
import 'package:cgpa_calculator/core/storage/marks.dart';
import 'package:cgpa_calculator/core/storage/startup.dart';
import 'package:cgpa_calculator/course.dart';
import 'package:cgpa_calculator/features/setup/owner_setup_page.dart';
import 'package:cgpa_calculator/shared/theme/circle_reveal.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/theme/theme_state.dart';
import 'package:cgpa_calculator/shared/widgets/not_found_page.dart';
import 'package:cgpa_calculator/sync.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

import '../../agent_toolchains/ui_check/ui_checks.dart';
import '../helpers/fake_data.dart';
import '../helpers/fonts.dart';
import 'recording_firestore.dart';

export '../helpers/fake_data.dart';
export 'recording_firestore.dart';

/// Failure classes, the first line of every report.
abstract final class Cause {
  static const layout = 'LAYOUT_ERROR';
  static const deadButton = 'DEAD_BUTTON';
  static const uncaught = 'UNCAUGHT_EXCEPTION';
  static const wrongRoute = 'WRONG_ROUTE';
  static const missingControl = 'MISSING_CONTROL';
  static const notPersisted = 'STATE_NOT_PERSISTED';
  static const assertion = 'ASSERTION_FAILED';
}

/// Structural ui_checks kinds a journey fails on (the rest are
/// ui_check.py's baseline business: contrast, tap size, truncation).
const journeyUiKinds = ['dead', 'overlap', 'off-edge'];

/// Pre-existing ui_checks lines, by route: each is already accepted in
/// agent_toolchains/ui_check/baseline (home_*, cal_month_*, cal_week_*), so
/// the check stays on for everything else. A listed line that stops showing
/// is fine (the screen was fixed).
final knownUiIssues = <RegExp, List<RegExp>>{
  // The nav pill's items and Home's icon buttons wrap their InkWell in
  // Semantics(excludeSemantics: true): announced as buttons, no tap action.
  RegExp(r'^/(home|expected|compare|offshoot)?$'): [
    RegExp(r'^dead: button "(Actual|Expected|Compare|Offshoot|More)" '),
    RegExp(
      r'^dead: button "(Export gradesheet|Scroll semesters (left|right))" ',
    ),
    // The add-course sheet's close and its category dropdown (d_add_course_*).
    RegExp(r'^dead: button "(Close|Counts as [^"]+)" '),
  ],
  // A course's summary and component cards open on tap, but their Semantics
  // drop the action (s_marks_*).
  RegExp(r'^/course/'): [
    RegExp(r'^dead: button "Secured so far '),
    RegExp(r'^dead: button "[^"]+, ([\d.]+ secured|not graded yet), '),
    // The component editor's "+ Part" (s_add_eval_*, s_edit_eval_*).
    RegExp(r'^dead: button "Add a part" '),
  ],
  RegExp(r'^/calendar$'): [
    // Month cells: a day is announced as a button but opens nothing.
    RegExp(
      r'^dead: button "\d{1,2} [A-Z][a-z]+(, today)?(, has dated work)?" ',
    ),
    // Week/Day: the header row is drawn over the hour labels under it.
    RegExp(r'^overlap: ".+" over "\d{1,2} (AM|PM)"$'),
  ],
};

/// The TestFailure [JourneyHarness._fail] throws once the report is written.
class _Reported extends TestFailure {
  _Reported(super.message);
}

class JourneyFailure implements Exception {
  JourneyFailure(this.cause, this.message);
  final String cause, message;
  @override
  String toString() => '$cause: $message';
}

/// A journey test: [body] boots one or more harnesses; the live one is
/// finished inside the test, pass or fail.
void journeyTest(
  String description,
  Future<void> Function(WidgetTester t) body,
) => testWidgets(description, (t) async {
  Object? failure;
  try {
    await body(t);
  } catch (e) {
    failure = e;
    rethrow;
  } finally {
    try {
      await JourneyHarness._live?.finish();
    } catch (_) {
      if (failure == null) rethrow;
    }
  }
});

class JourneyHarness {
  JourneyHarness._(this.t, this.flow, this.as, this.db, this.dir, this.size);

  final WidgetTester t;
  final String flow;
  final As as;
  final RecordingFirestore db;
  final Directory dir;
  final Size size;
  late GoRouter router;

  /// Every location the router showed, in order.
  final urlHistory = <String>[];

  /// Every layout error or exception the app raised, one line each.
  final errors = <String>[];

  /// Each step: label, outcome, location after it.
  final steps = <Map<String, Object?>>[];

  /// Run the structural ui_checks after each step.
  bool uiChecks = true;

  var _depth = 0;
  var _afterReload = false;
  String _step = 'boot';
  static var _firebaseReady = false;
  static var _fontsReady = false;
  static JourneyHarness? _live;

  /// Set while a fuzzer shrinks: reruns fail on purpose, so no reports print.
  static bool quiet = false;
  var _finished = false;
  SemanticsHandle? _semantics;

  /// Boots the app at [initialRoute] for [as]. [freshDevice] opens empty
  /// boxes (first run: degree setup); [afterSeed] runs once the data is in,
  /// before the first frame.
  static Future<JourneyHarness> boot(
    WidgetTester t, {
    required String flow,
    As as = As.student,
    String initialRoute = '/home',
    Size size = const Size(390, 844),
    bool freshDevice = false,
    void Function()? afterSeed,
  }) async {
    await _live?.finish();
    final (dir, db) =
        (await t.runAsync(() async {
          if (!_fontsReady) {
            await loadAppFonts();
            _fontsReady = true;
          }
          if (!_firebaseReady) {
            // Settings and setup read FirebaseAuth.instance.currentUser: a
            // mocked core app gives them a signed-out instance, nothing more.
            setupFirebaseCoreMocks();
            await Firebase.initializeApp();
            _firebaseReady = true;
          }
          final dir = await Directory.systemTemp.createTemp('pointer_journey_');
          Hive.init(dir.path);
          if (freshDevice) {
            await _openBoxes();
            AppSettings.instance = AppSettings();
          } else {
            await fillDevice();
            // What setup saves, so a reload reads the same degree back.
            await AppSettings.instance.saveDiscipline();
            AppSettings.attach(Hive.box('settingsBox'));
          }
          final db = RecordingFirestore(
            flow: flow,
            actor: as.name,
            actorEmail: as.email,
          )..recording = false;
          await seedFirestore(db);
          db.recording = true;
          return (dir, db);
        }))!;
    final h = JourneyHarness._(t, flow, as, db, dir, size);
    sharedDb = db;
    roleStore = RoleStore(db, me: as.email, myName: as.name);
    myRoles.value = as.roles;
    myUid = 'u-${as.name.toLowerCase().replaceAll(' ', '-')}';
    offeringSource = publishedOfferings();
    profileDue.value = false;
    ownerSetupDue.value = false;
    selectedprofile = 1;
    thm = AppPalette.byName(AppSettings.instance.theme);
    afterSeed?.call();
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    _live = h;
    // On for the whole journey: finders by label, and ui_checks' dead buttons.
    h._semantics = t.ensureSemantics();
    addTearDown(h._dispose);
    await h._guard('boot $initialRoute', () => h._mount(initialRoute));
    return h;
  }

  /// Every box the app opens at start, empty or as left on disk.
  static Future<void> _openBoxes() async {
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(CourseAdapter());
    registerMarksAdapters();
    await Sync.openBoxes();
    if (!Hive.isBoxOpen(marksBoxName)) await Hive.openBox(marksBoxName);
    for (final b in cacheBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  }

  /// Unmounts the app, lets its last Hive writes land, closes Hive and
  /// deletes the temp dir. [journeyTest] calls it inside the test: writes
  /// left pending in the fake clock's zone would block Hive.close for good
  /// once the test body has returned.
  Future<void> finish() async {
    if (_finished) return;
    _finished = true;
    if (identical(_live, this)) _live = null;
    router.routeInformationProvider.removeListener(_track);
    final old = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString());
    try {
      await t.pumpWidget(const SizedBox.shrink());
      await settle(2);
    } finally {
      FlutterError.onError = old;
    }
    router.dispose();
    _semantics?.dispose();
    _resetGlobals();
    await _closeHive();
    await t.runAsync(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
  }

  /// Closes every box. A box write the app started runs in the fake
  /// clock's zone and moves only when frames pump, so the close is started
  /// for real and frames pump until it is done.
  Future<void> _closeHive() async {
    var done = false;
    Object? error;
    await t.runAsync(() async {
      Hive.close().then(
        (_) => done = true,
        onError: (Object e) {
          error = e;
          done = true;
        },
      );
    });
    for (var i = 0; i < 300 && !done; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    if (error != null) throw StateError('Hive.close failed: $error');
    if (!done) throw StateError('Hive.close did not finish');
  }

  /// The test's last line of defence when [finish] did not run.
  Future<void> _dispose() async {
    t.view.reset();
    if (_finished) return;
    _semantics?.dispose();
    _finished = true;
    if (identical(_live, this)) _live = null;
    _resetGlobals();
    try {
      await Hive.close().timeout(const Duration(seconds: 5));
    } on Object {
      // A write stuck in the dead fake zone: the next boot inits a new dir.
    }
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  void _resetGlobals() {
    roleStore = null;
    myRoles.value = MyRoles.none;
    myUid = null;
    offeringSource = null;
    viewAs.value = null;
    workingAs.value = null;
    profileDue.value = false;
    ownerSetupDue.value = false;
    offshootHiddenNow.value = false;
    selectedprofile = 1;
    if (identical(appRouterRef, router)) appRouterRef = null;
    AppSettings.instance = AppSettings();
    thm = AppPalette.byName('White');
    GoRouter.optionURLReflectsImperativeAPIs = false;
  }

  Future<void> _mount(String location) async {
    // As main.dart: pages opened with push show their path too.
    GoRouter.optionURLReflectsImperativeAPIs = true;
    router = GoRouter(
      initialLocation: location,
      routes: appRoutes,
      refreshListenable: Listenable.merge([profileDue, ownerSetupDue, myRoles]),
      // As lib/app/router.dart's appRouter.
      redirect: (_, s) {
        leaveRoleOutside(s.matchedLocation);
        return profileGate(s.matchedLocation) ?? movedPath(s.uri);
      },
      errorBuilder: (_, _) => const NotFoundPage(),
    );
    appRouterRef = router;
    router.routeInformationProvider.addListener(_track);
    await t.pumpWidget(
      ValueListenableBuilder(
        valueListenable: themeVersion,
        builder:
            (_, _, _) => MaterialApp.router(
              title: 'Pointer',
              debugShowCheckedModeBanner: false,
              theme: thm.materialTheme,
              themeAnimationDuration: Duration.zero,
              routerConfig: router,
              builder:
                  (_, child) =>
                      ThemeReveal.root(TapOriginTracker(child: child!)),
            ),
      ),
    );
    await settle();
    _track();
  }

  void _track() {
    final at = location;
    if (urlHistory.isEmpty || urlHistory.last != at) urlHistory.add(at);
  }

  /// Where the router is now (path and query).
  /// What the address bar shows (main.dart reflects pushes in it too).
  String get location => router.routeInformationProvider.value.uri.toString();

  /// Lets fake Firestore and Hive futures finish and frames run (the
  /// pulsing Reported tab never settles, so no pumpAndSettle).
  Future<void> settle([int rounds = 8]) async {
    for (var i = 0; i < rounds; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Runs a storage call (Hive, a store) on real time: awaited on the
  /// test's fake clock it never completes.
  Future<T> io<T>(Future<T> Function() body) async {
    final r = await t.runAsync(body);
    await settle(2);
    return r as T;
  }

  // ---- Actions ------------------------------------------------------------

  /// One named step: runs [action], settles, then checks errors and the
  /// structural ui_checks.
  Future<void> step(String label, Future<void> Function() action) =>
      _guard(label, () async {
        await action();
        await settle();
        await _checkScreen();
      }, named: true);

  Future<void> go(String route) => _guard('go $route', () async {
    _afterReload = false;
    router.go(route);
    await settle();
  });

  Future<void> tap(Finder f, {bool warnIfMissed = true}) =>
      _guard('tap ${f.describeMatch(Plurality.one)}', () async {
        _afterReload = false;
        final target = await _reveal(f);
        await t.tap(target, warnIfMissed: warnIfMissed);
        await settle();
      });

  Future<void> tapText(String text) => tap(find.text(text));

  Future<void> tapKey(String key) => tap(find.byKey(ValueKey(key)));

  Future<void> enterText(Finder f, String value) =>
      _guard('type "$value"', () async {
        _afterReload = false;
        final target = await _reveal(f);
        await t.enterText(target, value);
        await settle();
      });

  Future<void> drag(Finder f, Offset by) => _guard('drag $by', () async {
    _afterReload = false;
    await t.drag(await _reveal(f), by);
    await settle();
  });

  /// A page reload: the tree is unmounted, every Hive box is closed and
  /// reopened from disk, settings are read back as at startup, and a fresh
  /// router opens the same address. The RecordingFirestore stays (the
  /// server keeps its data).
  Future<void> reload() => _guard('reload', () async {
    final at = location;
    router.routeInformationProvider.removeListener(_track);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(2);
    router.dispose();
    await _closeHive();
    await t.runAsync(() async {
      Hive.init(dir.path);
      await _openBoxes();
      await basicStartup();
    });
    selectedprofile = 1;
    thm = AppPalette.byName(AppSettings.instance.theme);
    // As main.dart decides it at start.
    ownerSetupDue.value = ownerSetupNeeded(
      myRoles.value,
      myRoles.value.email,
      Hive.box('settingsBox').get('campus') as String?,
    );
    await _mount(at);
    _afterReload = true;
  });

  /// Scrolls until [f] is on screen, as a person would; MISSING_CONTROL if
  /// it never shows.
  Future<void> scrollTo(Finder f) =>
      _guard('scroll to ${f.describeMatch(Plurality.one)}', () => _reveal(f));

  /// The first match of [f], scrolled into view; MISSING_CONTROL if none.
  Future<Finder> _reveal(Finder f) async {
    if (_count(f) == 0) {
      for (final s in find.byType(Scrollable).evaluate().toList()) {
        final st = (s as StatefulElement).state as ScrollableState;
        final dir = st.axisDirection;
        if (dir != AxisDirection.down && dir != AxisDirection.right) continue;
        final step = dir == AxisDirection.down ? 200.0 : 120.0;
        // Ahead first, then back (a list scrolled past it).
        for (final delta in [step, -step]) {
          try {
            await t.scrollUntilVisible(
              f,
              delta,
              scrollable: find.byElementPredicate((e) => identical(e, s)),
              maxScrolls: 30,
            );
          } on Object {
            // Not this way, or not in this list.
          }
          if (_count(f) > 0) break;
        }
        if (_count(f) > 0) break;
      }
    }
    if (_count(f) == 0) {
      throw JourneyFailure(
        Cause.missingControl,
        'no ${f.describeMatch(Plurality.one)} on $location',
      );
    }
    final first = f.first;
    await t.ensureVisible(first);
    await t.pump();
    return first;
  }

  static int _count(Finder f) {
    try {
      return f.evaluate().length;
    } on StateError {
      return 0; // A finder built on .first of nothing.
    }
  }

  /// The text fields under the caption [label] (a form column's header): an
  /// exact String, or a RegExp over the caption.
  Finder fieldUnder(Pattern label) => find.descendant(
    of:
        find
            .ancestor(
              of:
                  label is String
                      ? find.text(label)
                      : find.textContaining(label),
              matching: find.byType(Column),
            )
            .first,
    matching: find.byType(EditableText),
  );

  /// The empty text field showing [hint].
  Finder fieldWithHint(String hint) => find.descendant(
    of: find.ancestor(of: find.text(hint), matching: find.byType(TextField)),
    matching: find.byType(EditableText),
  );

  /// The stored course [id] (in [sem] when given), or null.
  Course? course(String id, {String? sem}) =>
      Hive.box<Course>('coursesBox').values
          .where((c) => c.id == id && (sem == null || c.sem == sem))
          .firstOrNull;

  // ---- Assertions ---------------------------------------------------------

  /// Asserts the location: an exact String, or a RegExp over it.
  void expectRoute(Pattern expected) => _check('expectRoute $expected', () {
    final at = location;
    final ok = expected is RegExp ? expected.hasMatch(at) : at == expected;
    if (!ok) {
      throw JourneyFailure(
        Cause.wrongRoute,
        'expected route $expected but at $at',
      );
    }
  });

  void expectVisible(String text) => _check(
    'expectVisible "$text"',
    () => expect(find.text(text), findsWidgets, reason: '"$text" on $location'),
  );

  void expectAbsent(String text) => _check(
    'expectAbsent "$text"',
    () => expect(find.text(text), findsNothing, reason: '"$text" on $location'),
  );

  /// Any assertion of the journey's own, classified and reported.
  void check(String label, void Function() body) => _check(label, body);

  // ---- Checks and reports -------------------------------------------------

  Future<void> _checkScreen() async {
    if (!uiChecks) return;
    final at = location;
    final known = [
      for (final e in knownUiIssues.entries)
        if (e.key.hasMatch(Uri.parse(at).path)) ...e.value,
    ];
    final issues = [
      for (final l in await uiIssues(t))
        if (journeyUiKinds.any((k) => l.startsWith('$k:')) &&
            !known.any((k) => k.hasMatch(l)))
          l,
    ];
    if (issues.isEmpty) return;
    final dead = issues.any((l) => l.startsWith('dead:'));
    throw JourneyFailure(
      dead ? Cause.deadButton : Cause.layout,
      'ui_checks on $at:\n  ${issues.join('\n  ')}',
    );
  }

  static String _causeOf(FlutterErrorDetails d) {
    final s = d.exceptionAsString();
    return d.library == 'rendering library' || s.contains('overflowed')
        ? Cause.layout
        : Cause.uncaught;
  }

  Future<T> _guard<T>(
    String label,
    Future<T> Function() body, {
    bool named = false,
  }) async {
    if (_depth > 0) return body();
    _depth++;
    _step = label;
    final old = FlutterError.onError;
    final caught = <FlutterErrorDetails>[];
    FlutterError.onError = caught.add;
    try {
      final r = await body();
      if (caught.isNotEmpty) {
        throw JourneyFailure(
          _causeOf(caught.first),
          caught.map((d) => d.exceptionAsString().split('\n').first).join('\n'),
        );
      }
      if (named) steps.add({'step': label, 'ok': true, 'at': location});
      return r;
    } catch (e, st) {
      errors.addAll(caught.map((d) => d.exceptionAsString().split('\n').first));
      _fail(label, e, st);
    } finally {
      FlutterError.onError = old;
      _depth--;
    }
  }

  void _check(String label, void Function() body) {
    try {
      body();
    } catch (e, st) {
      _fail(label, e, st);
    }
  }

  /// Writes the report, prints it, and fails the test.
  Never _fail(String label, Object e, StackTrace st) {
    // A nested check (expectRoute inside step) already wrote the report:
    // keep its class (WRONG_ROUTE, ...) instead of re-filing it as an assertion.
    if (e is _Reported) Error.throwWithStackTrace(e, st);
    final cause = switch (e) {
      JourneyFailure(:final cause) => cause,
      _ when errors.isNotEmpty => Cause.uncaught,
      TestFailure() when _afterReload => Cause.notPersisted,
      TestFailure() => Cause.assertion,
      _ => Cause.uncaught,
    };
    final message = e is JourneyFailure ? e.message : '$e'.trim();
    final at = _safe(() => location, '?');
    steps.add({'step': label, 'ok': false, 'at': at});
    final report = {
      'flow': flow,
      'class': cause,
      'failedStep': label,
      'inStep': _step,
      'message': message,
      'actor': as.name,
      'location': at,
      'urlTrace': urlHistory,
      'errors': errors,
      'hive': _safe(hiveSummary, const {}),
      'screenText': _safe(screenText, const <String>[]),
      'recordedWrites': db.recorded.length,
      'writes': _safe(db.summary, const {}),
      'steps': steps,
    };
    final out = File('build/qa/journeys/failures/$flow.json');
    _safe(() {
      out.parent.createSync(recursive: true);
      out.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
    }, null);
    if (!quiet) {
      _print(report, cause, label, message, out.path);
    }
    Error.throwWithStackTrace(_Reported('$cause in "$label": $message'), st);
  }

  void _print(
    Map<String, Object?> report,
    String cause,
    String label,
    String message,
    String path,
  ) {
    debugPrint(
      [
        '======== JOURNEY FAILURE: $flow ========',
        'CLASS: $cause',
        'FAILED STEP: $label${label == _step ? '' : ' (in "$_step")'}',
        'URL TRACE: ${urlHistory.join(' -> ')}',
        'ERRORS: ${errors.isEmpty ? 'none' : errors.join(' | ')}',
        'HIVE SUMMARY: ${jsonEncode(report['hive'])}',
        'RECORDED WRITES COUNT: ${db.recorded.length}',
        'SCREEN TEXT: ${(report['screenText'] as List).take(40).join(' | ')}',
        'MESSAGE: $message',
        'REPORT: $path',
        '========================================',
      ].join('\n'),
    );
  }

  static T _safe<T>(T Function() f, T fallback) {
    try {
      return f();
    } on Object {
      return fallback;
    }
  }

  /// The texts on screen now, in tree order.
  List<String> screenText() => [
    for (final e in find.byType(RichText).evaluate())
      if ((e.widget as RichText).text.toPlainText().trim() case final s
          when s.isNotEmpty)
        s,
  ];

  /// Entries per open box, and the settings that steer the screens.
  Map<String, Object?> hiveSummary() => {
    for (final n in ['coursesBox', 'offshootBox'])
      if (Hive.isBoxOpen(n)) n: Hive.box<Course>(n).length,
    for (final n in [marksBoxName, 'settingsBox', ...cacheBoxes])
      if (Hive.isBoxOpen(n)) n: Hive.box(n).length,
    'theme': AppSettings.instance.theme,
    'sem': AppSettings.instance.sem,
  };
}

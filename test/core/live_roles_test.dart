import 'package:cgpa_calculator/app/module.dart';
import 'package:cgpa_calculator/app/tier_loader.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/prefetch/live_runner.dart';
import 'package:cgpa_calculator/core/prefetch/learned.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _day = 86400000;
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  late Head head;
  late Map<String, Object> disk;
  late ScreenScore scores;
  late ChangeNotifier moved, roles;
  late List<String> ran;
  var open = false;
  var down = false, front = true;
  var rechecks = 0;

  LearnedSelect sel() => LearnedSelect(
    scores: scores,
    tiers: const {'reviews': 2, 'resources': 2},
    head: () => head,
    get: (k) => disk[k],
    put: (k, v) => disk[k] = v,
    nowMs: () => 100 * _day,
  );
  DataJob job(String id, int tier, {String? m, bool cheap = false}) =>
      DataJob(id, tier, () async => ran.add(id), markerPath: m, cheap: cheap);
  late List<DataJob> jobs;
  late LiveRunner runner;
  Future<void> boot({Duration every = const Duration(hours: 6)}) async {
    runner = LiveRunner(
      jobs: () => jobs,
      sel: sel(),
      ready: Future.value(),
      moved: moved,
      roles: roles,
      open: () => open ? 'resources' : null,
      foreground: () => front,
      socketDown: () => down,
      recheck: () async => rechecks++,
      debounce: Duration.zero,
      recheckEvery: every,
      gap: Duration.zero,
    )..start();
  }

  setUp(() {
    head = const Head(v: {'reviews': 1, 'resources': 1, 'timetable': 1});
    disk = {};
    scores = ScreenScore(
      load: () => disk.map((k, v) => MapEntry(k, v)),
      save: (k, v) => disk[k] = v,
      nowMs: () => 100 * _day,
    );
    scores.add('reviews');
    moved = ChangeNotifier();
    roles = ChangeNotifier();
    ran = [];
    open = down = false;
    front = true;
    rechecks = 0;
    jobs = [
      job('reviews:most', 2, m: 'reviews'),
      job('resources:dept', 2, m: 'resources'),
      job('calendar:timetable', 2, m: 'timetable', cheap: true),
      job('static:x', 2),
    ];
  });
  tearDown(() => runner.stop());

  void bump() => moved.notifyListeners();

  test('a marker move re-runs a likely or cheap job once; no loop', () async {
    await boot();
    head = const Head(v: {'reviews': 2, 'resources': 2, 'timetable': 2});
    bump();
    await _settle();
    // resources is not likely and not open: waits for a visit
    expect(ran, ['reviews:most', 'calendar:timetable']);
    bump(); // same markers again: nothing
    await _settle();
    expect(ran, hasLength(2));
  });

  test('an open screen re-queues too; a job with no marker never', () async {
    open = true;
    await boot();
    head = const Head(v: {'resources': 5});
    bump();
    await _settle();
    expect(ran, ['resources:dept']);
  });

  test('a failing job is not retried until the next move', () async {
    var n = 0;
    jobs = [
      DataJob('reviews:most', 2, () async {
        n++;
        throw StateError('x');
      }, markerPath: 'reviews'),
    ];
    await boot();
    head = const Head(v: {'reviews': 2});
    bump();
    await _settle();
    bump();
    await _settle();
    expect(n, 1);
  });

  test('a grant runs the new reach once, level 4 last', () async {
    await boot();
    jobs = [...jobs, job('admin:b', 4), job('admin:a', 3)];
    roles.notifyListeners();
    await _settle();
    expect(ran, ['admin:a', 'admin:b']);
    roles.notifyListeners(); // nothing new
    await _settle();
    expect(ran, hasLength(2));
  });

  test(
    'socket down: every headMaxAge, in front, the head is read once and checked',
    () async {
      down = true;
      await boot(every: const Duration(milliseconds: 20));
      head = const Head(v: {'timetable': 9});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(rechecks, 1);
      expect(ran, ['calendar:timetable']);
      front = false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(rechecks, 1); // backgrounded: no read
    },
  );

  test('a grant that arrives later loads the admin tier', () async {
    final log = <String>[];
    var granted = false;
    final lib = DeferredLib(() async => log.add('admin'));
    final changes = ChangeNotifier();
    await loadTiers(
      mods: [FeatureModule(id: 'admin', lib: lib)],
      rolesReady: Future.value(),
      hasGrant: () => granted,
      rolesChanged: changes,
      delay: Duration.zero,
      online: () => true,
    );
    expect(log, isEmpty);
    granted = true;
    changes.notifyListeners();
    await _settle();
    expect(log, ['admin']);
  });
}

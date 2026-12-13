import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/prefetch/learned.dart';
import 'package:cgpa_calculator/core/prefetch/prefetch.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:flutter_test/flutter_test.dart';

const _day = 86400000;

void main() {
  late int now;
  late Map<String, Object> disk;
  late Head head;
  late ScreenScore scores;
  var live = true, net = true;
  setUp(() {
    live = net = true;
    resetPrefetch();
    now = 100 * _day;
    disk = {seededKey: true};
    head = const Head(v: {'reviews': 3, 'resources': 5});
    scores = ScreenScore(
      load: () => disk.map((k, v) => MapEntry(k, v)),
      save: (k, v) => disk[k] = v,
      nowMs: () => now,
    );
  });
  LearnedSelect sel({String? open}) => LearnedSelect(
    scores: scores,
    tiers: {for (var i = 0; i < 12; i++) 's$i': 2, 'reviews': 2},
    head: () => head,
    get: (k) => disk[k],
    put: (k, v) => disk[k] = v,
    nowMs: () => now,
    live: () => live,
    online: () => net,
    open: open,
  );
  final reviews = DataJob(
    'reviews:most',
    2,
    () async => 1,
    markerPath: 'reviews',
  );
  final resources = DataJob(
    'resources:dept:CS',
    2,
    () async => 1,
    markerPath: 'resources',
  );
  final cheap = DataJob(
    'calendar:timetable',
    2,
    () async => 1,
    markerPath: 'timetable',
    cheap: true,
  );

  test('first run runs everything, then the flag ends it', () {
    disk.remove(seededKey);
    final s = sel();
    expect(s.firstRun, isTrue);
    expect([reviews, resources, cheap].where(s.leftOut), isEmpty);
    s.markSeeded();
    expect(sel().firstRun, isFalse);
  });

  test('a visit does not end the first run: only the flag does', () {
    disk.remove(seededKey);
    scores.add('home'); // scored before the selector is built at startup
    expect(sel().firstRun, isTrue);
  });

  test('socket not live: a saved marker proves nothing, the job runs', () {
    scores.add('reviews');
    final s = sel();
    s.ran(reviews);
    expect(s.leftOut(reviews), isTrue);
    live = false;
    expect(s.leftOut(reviews), isFalse);
  });

  test('offline or not live: ran() stamps no marker', () {
    scores.add('reviews');
    net = false;
    sel().ran(reviews);
    net = true;
    expect(sel().leftOut(reviews), isFalse);
    live = false;
    sel().ran(reviews);
    live = true;
    expect(sel().leftOut(reviews), isFalse);
  });

  test('only likely screens run; cheap always; open screen too', () {
    for (var i = 0; i < 9; i++) {
      scores.add('s$i'); // 9 screens in tier 2: one falls out of the top 8
    }
    scores.add('reviews');
    scores.add('reviews');
    final s = sel();
    expect(s.leftOut(reviews), isFalse);
    expect(s.leftOut(resources), isTrue);
    expect(s.leftOut(cheap), isFalse);
    expect(sel(open: 'resources').leftOut(resources), isFalse);
  });

  test(
    'cheap timetable job ignores a zero score, waits only for its marker',
    () {
      scores.add('reviews'); // calendar itself never visited
      head = const Head(v: {'timetable': 7});
      final s = sel();
      expect(s.leftOut(cheap), isFalse);
      s.ran(cheap);
      expect(s.leftOut(cheap), isTrue);
      head = const Head(v: {'timetable': 8});
      expect(s.leftOut(cheap), isFalse);
    },
  );

  test('score >= 0.5 keeps a screen even outside the top 8', () {
    for (var i = 0; i < 12; i++) {
      scores.add('s$i');
    }
    scores.add('resources'); // score 1, tier unknown -> 2: beyond top 8
    for (var i = 0; i < 12; i++) {
      scores.add('s$i');
    }
    expect(sel().leftOut(resources), isFalse);
  });

  test('a week of silence decays a screen out', () {
    scores.add('reviews');
    scores.add('s1'); // keeps the first-run end independent of reviews
    for (var i = 2; i < 9; i++) {
      scores.add('s$i');
    }
    expect(sel().leftOut(reviews), isFalse); // top of its tier
    now += 14 * _day; // 1 -> 0.25, and 9 others share the top 8
    for (var i = 1; i < 9; i++) {
      scores.add('s$i');
    }
    expect(sel().leftOut(reviews), isTrue);
  });

  test('equal marker leaves it out, a moved marker runs, trust expires', () {
    scores.add('reviews');
    var s = sel();
    expect(s.leftOut(reviews), isFalse);
    s.ran(reviews);
    expect(s.leftOut(reviews), isTrue);
    head = const Head(v: {'reviews': 4});
    expect(s.leftOut(reviews), isFalse);
    head = const Head(v: {'reviews': 3});
    now += 2 * _day;
    scores.add('reviews');
    s = sel();
    expect(s.leftOut(reviews), isFalse);
  });

  test('no marker on the head means run', () {
    scores.add('reviews');
    head = const Head();
    final s = sel();
    s.ran(reviews);
    expect(s.leftOut(reviews), isFalse);
  });

  test(
    'prioritise puts the open screen first, cheap and unmoved honoured',
    () async {
      final ran = <String>[];
      DataJob j(String id, int t) => DataJob(id, t, () async => ran.add(id));
      final r = TierRunner()..prioritise(['reviews:b']);
      await r.run(
        [j('x:a', 2), j('reviews:b', 4), j('x:c', 3)],
        delay: Duration.zero,
        gap: Duration.zero,
        online: () => true,
      );
      expect(ran, ['reviews:b', 'x:a', 'x:c']);
    },
  );

  test('levelsOf with no priority keeps three levels', () {
    final l = levelsOf([DataJob('a:b', 2, () async => 1)]);
    expect(l.length, 3);
  });
}

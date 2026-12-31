import 'dart:convert';

import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/models/elective.dart';
import 'package:cgpa_calculator/core/prefetch/learned.dart';
import 'package:cgpa_calculator/core/prefetch/tier_runner.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:cgpa_calculator/core/usage/user_habits.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Map<String, Object> disk;
  late ScreenScore scores;
  var now = 100 * 86400000;

  setUp(() {
    disk = {};
    scores = ScreenScore(
      load: () => disk.map((k, v) => MapEntry(k, v)),
      save: (k, v) => disk[k] = v,
      nowMs: () => now,
    );
  });

  test('7B: persists calendar view/filters and bounded 20-item course LRU', () {
    final h = UserHabits(
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      scores: scores,
    );
    h.saveCalView('week', filters: ['exams', 'labs', '']);
    final cal = h.readCalView();
    expect(cal?.view, 'week');
    expect(cal?.filters, ['exams', 'labs']);

    for (var i = 1; i <= 25; i++) {
      h.recordCourseOpen('cs f$i');
    }
    final top = h.topCourses();
    expect(top.length, maxHabitCourses);
    expect(top.first, 'CS F25');
    expect(top.contains('CS F1'), isFalse);

    h.recordCourseOpen('CS F10');
    expect(h.topCourses().first, 'CS F10');
    expect(h.topCourses().length, maxHabitCourses);
  });

  test('7C: maps elective tags, flushes max 60 valid votes, caches GET /learn/tags', () async {
    expect(courseTagOfElective(Elective.cdc1), 'CORE');
    expect(courseTagOfElective(Elective.del2), 'DEL');
    expect(courseTagOfElective(Elective.humanity), 'HUEL');
    expect(courseTagOfElective(Elective.open), 'OPEL');
    expect(courseTagOfElective(null), isNull);

    Map<String, dynamic>? posted;
    var gets = 0;
    final feed = SharedFeed(
      url: 'https://w.test',
      token: () async => 'tok',
      online: () => true,
      send: ({
        required method,
        required url,
        required headers,
        body,
        keepalive = false,
      }) async {
        if (method == 'POST') {
          posted = jsonDecode(body!) as Map<String, dynamic>;
          return (status: 200, body: '{"updated":60}', etag: null, marker: null);
        }
        gets++;
        return (
          status: 200,
          body: jsonEncode({
            'campus': 'goa',
            'updatedAt': 1000,
            'cohortSize': 100,
            'courses': {
              'HSS F222': {
                'CORE': 0,
                'DEL': 1,
                'HUEL': 11,
                'OPEL': 0,
                'total': 12,
              },
            },
          }),
          etag: null,
          marker: null,
        );
      },
    );
    final h = UserHabits(
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      feed: feed,
      scores: scores,
      nowMs: () => now,
      tagDebounce: const Duration(milliseconds: 5),
    );
    final batch = <String, String>{
      for (var i = 0; i < 65; i++) 'CS F${100 + i}': 'DEL',
      'bad!': 'DEL',
      'CS F999': 'INVALID',
    };
    h.scheduleTagSubmission('goa', batch);
    expect(await h.flushTags(), isTrue);
    expect((posted!['tags'] as List).length, 60);
    expect(posted!['campus'], 'goa');

    final snap1 = await h.learnedTags('goa');
    final snap2 = await h.learnedTags('goa');
    expect(gets, 1);
    // 12 votes, cohort 100 (min 10): HUEL 11/12 has Wilson ~0.65 >= 0.55.
    expect(snap1!.cohortSize, 100);
    expect(snap1.consensusTag('hss f222'), 'HUEL');
    expect(snap2!.consensusTag('HSS F222'), 'HUEL');
    h.dispose();
  });

  test('7D + 7A: cold-start defaults seed fresh device once; returning users skip low-use modules', () async {
    var calls = 0;
    final feed = SharedFeed(
      url: 'https://w.test',
      token: () async => 'tok',
      online: () => true,
      send: ({
        required method,
        required url,
        required headers,
        body,
        keepalive = false,
      }) async {
        calls++;
        return (
          status: 200,
          body: jsonEncode({
            'campus': 'goa',
            'updatedAt': 1234,
            'screens': ['/resources', 'calendar'],
            'actions': ['course_open'],
          }),
          etag: null,
          marker: null,
        );
      },
    );
    final h = UserHabits(
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      feed: feed,
      scores: scores,
      nowMs: () => now,
    );

    final seeded = await h.seedColdStartDefaults('goa');
    expect(seeded!.screens, ['/resources', 'calendar']);
    // Second call is a no-op (once per fresh device).
    expect(await h.seedColdStartDefaults('goa'), isNull);
    expect(calls, 1);

    // Fresh device (scores not seen yet) uses cold-start prior.
    disk[seededKey] = true;
    final resources = DataJob('resources:dept:CS', 2, () async => 1);
    final reviews = DataJob('reviews:most', 2, () async => 1);
    final freshSel = LearnedSelect(
      scores: scores,
      tiers: const {'resources': 2, 'reviews': 2},
      head: () => const Head(),
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      nowMs: () => now,
      live: () => true,
      online: () => true,
    );
    expect(freshSel.leftOut(resources), isFalse);
    expect(freshSel.leftOut(reviews), isTrue);

    // Returning user with personal scores skips non-cheap modules with zero score.
    for (var i = 0; i < 10; i++) {
      scores.add('s$i');
    }
    final returningSel = LearnedSelect(
      scores: scores,
      tiers: {for (var i = 0; i < 10; i++) 's$i': 2, 'resources': 2},
      head: () => const Head(),
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      nowMs: () => now,
      live: () => true,
      online: () => true,
    );
    expect(returningSel.leftOut(resources), isTrue);
  });

  test('7C: voteCourseCategory sends only known hand-set categories', () async {
    Map<String, dynamic>? posted;
    final feed = SharedFeed(
      url: 'https://w.test',
      token: () async => 'tok',
      online: () => true,
      send: ({
        required method,
        required url,
        required headers,
        body,
        keepalive = false,
      }) async {
        posted = jsonDecode(body!) as Map<String, dynamic>;
        return (status: 200, body: '{}', etag: null, marker: null);
      },
    );
    final h = UserHabits(
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      feed: feed,
      scores: scores,
      discipline: () => '',
      tagDebounce: const Duration(hours: 1),
    );
    h.voteCourseCategory('goa', 'hss f222', Elective.humanity.tag);
    h.voteCourseCategory('goa', 'CS F111', 'CDC'); // unknown tag: skipped
    h.voteCourseCategory('goa', 'CS F112', ''); // no category: skipped
    h.voteCourseCategory(null, 'CS F113', Elective.open.tag); // no campus
    expect(await h.flushTags(), isTrue);
    expect(posted, {
      'campus': 'goa',
      'tags': [
        {'course_id': 'HSS F222', 'tag': 'HUEL'},
      ],
    });
    h.dispose();
  });

  group('7C per-degree votes', () {
    Future<List<Map<String, dynamic>>> votes(
      String discipline,
      Map<String, String> tags,
    ) async {
      Map<String, dynamic>? posted;
      final feed = SharedFeed(
        url: 'https://w.test',
        token: () async => 'tok',
        online: () => true,
        send: ({
          required method,
          required url,
          required headers,
          body,
          keepalive = false,
        }) async {
          posted = jsonDecode(body!) as Map<String, dynamic>;
          return (status: 200, body: '{}', etag: null, marker: null);
        },
      );
      final h = UserHabits(
        get: (k) => disk[k],
        put: (k, v) => disk[k] = v,
        feed: feed,
        scores: scores,
        discipline: () => discipline,
        tagDebounce: const Duration(hours: 1),
      );
      h.scheduleTagSubmission('goa', tags);
      await h.flushTags();
      h.dispose();
      return [for (final t in posted!['tags'] as List) Map.from(t as Map)];
    }

    test('single degree: every tag goes to its one programme', () async {
      expect(await votes('A7', {'CS F211': 'CORE', 'HSS F222': 'HUEL'}), [
        {'course_id': 'CS F211', 'tag': 'CORE', 'prog': 'A7'},
        {'course_id': 'HSS F222', 'tag': 'HUEL', 'prog': 'A7'},
      ]);
      expect(tagVoteProgs('ME F211', 'DEL', '--A4'), ['A4']);
    });

    test('dual degree: CORE/DEL of one half go to that half only', () async {
      expect(await votes('B3A7', {'CS F301': 'DEL', 'ECON F211': 'CORE'}), [
        {'course_id': 'CS F301', 'tag': 'DEL', 'prog': 'A7'},
        {'course_id': 'ECON F211', 'tag': 'CORE', 'prog': 'B3'},
      ]);
    });

    test('dual degree: HUEL, OPEL and other departments go to both', () async {
      expect(
        await votes('B3A7', {
          'HSS F222': 'HUEL',
          'ME F341': 'OPEL',
          'MATH F231': 'DEL',
        }),
        [
          {'course_id': 'HSS F222', 'tag': 'HUEL', 'prog': 'B3'},
          {'course_id': 'HSS F222', 'tag': 'HUEL', 'prog': 'A7'},
          {'course_id': 'ME F341', 'tag': 'OPEL', 'prog': 'B3'},
          {'course_id': 'ME F341', 'tag': 'OPEL', 'prog': 'A7'},
          {'course_id': 'MATH F231', 'tag': 'DEL', 'prog': 'B3'},
          {'course_id': 'MATH F231', 'tag': 'DEL', 'prog': 'A7'},
        ],
      );
    });

    test('GET passes prog and caches per programme', () async {
      final urls = <String>[];
      final feed = SharedFeed(
        url: 'https://w.test',
        token: () async => 'tok',
        online: () => true,
        send: ({
          required method,
          required url,
          required headers,
          body,
          keepalive = false,
        }) async {
          urls.add(url);
          return (
            status: 200,
            body: jsonEncode({'campus': 'goa', 'cohortSize': 20, 'courses': {}}),
            etag: null,
            marker: null,
          );
        },
      );
      final h = UserHabits(
        get: (k) => disk[k],
        put: (k, v) => disk[k] = v,
        feed: feed,
        scores: scores,
        nowMs: () => now,
      );
      await h.learnedTags('goa', prog: 'A7');
      await h.learnedTags('goa', prog: 'A7');
      await h.learnedTags('goa', prog: 'B3');
      expect(urls, [
        'https://w.test/learn/tags/goa?prog=A7',
        'https://w.test/learn/tags/goa?prog=B3',
      ]);
      expect(h.peekLearnedTags('goa', prog: 'A7')?.cohortSize, 20);
      expect(h.peekLearnedTags('goa'), isNull);
    });
  });

  group('7C consensus', () {
    CourseTagVotes unanimous(int n, {CourseTagVotes? recent}) =>
        CourseTagVotes(del: n, total: n, recent: recent);

    test('known course needs round(sqrt(N)) votes, 5 to 35', () {
      for (final (cohort, need) in [(20, 5), (100, 10), (400, 20), (1200, 35)]) {
        expect(unanimous(need).consensusTag(cohortSize: cohort), 'DEL');
        expect(
          unanimous(need - 1).consensusTag(cohortSize: cohort),
          isNull,
          reason: 'N=$cohort',
        );
      }
    });

    test('new course needs round(0.6 * sqrt(N)) votes, 3 to 20', () {
      for (final (cohort, need) in [(20, 3), (100, 6), (400, 12), (1200, 20)]) {
        expect(
          unanimous(need).consensusTag(cohortSize: cohort, isNewCourse: true),
          'DEL',
        );
        expect(
          unanimous(
            need - 1,
          ).consensusTag(cohortSize: cohort, isNewCourse: true),
          isNull,
          reason: 'N=$cohort',
        );
      }
    });

    test('Wilson lower bound rejects a split vote', () {
      expect(wilsonLower(5, 5), closeTo(0.566, 0.001));
      expect(wilsonLower(3, 3), closeTo(0.438, 0.001));
      // N=100: 10 votes, 7 DEL / 3 OPEL -> lower bound ~0.40 < 0.55.
      const split = CourseTagVotes(del: 7, opel: 3, total: 10);
      expect(split.consensusTag(cohortSize: 100), isNull);
      // 20 of 22 agree -> ~0.72.
      const strong = CourseTagVotes(del: 20, opel: 2, total: 22);
      expect(strong.consensusTag(cohortSize: 100), 'DEL');
      // A new course accepts a lower bar (0.43): 6/7 HUEL passes.
      const fresh = CourseTagVotes(huel: 6, del: 1, total: 7);
      expect(fresh.consensusTag(cohortSize: 100), isNull); // known: too few
      expect(fresh.consensusTag(cohortSize: 100, isNewCourse: true), 'HUEL');
    });

    test('an exact tie for the lead is no consensus', () {
      // 500/500 on a new course clears the 0.43 bar (~0.47) but has no leader.
      const tie = CourseTagVotes(del: 500, opel: 500, total: 1000);
      expect(tie.consensusTag(cohortSize: 100, isNewCourse: true), isNull);
      expect(tie.consensusTag(cohortSize: 100), isNull);
      const lead = CourseTagVotes(del: 501, opel: 499, total: 1000);
      expect(lead.consensusTag(cohortSize: 100, isNewCourse: true), 'DEL');
    });

    test('the 180-day window wins when it alone has enough votes', () {
      // All time says DEL, the last 180 days say OPEL.
      final moved = CourseTagVotes(
        del: 40,
        opel: 12,
        total: 52,
        recent: unanimous(0).copyWithOpel(12),
      );
      expect(moved.consensusTag(cohortSize: 100), 'OPEL');
      // Too few recent votes: all time decides.
      final thin = CourseTagVotes(
        del: 40,
        opel: 4,
        total: 44,
        recent: unanimous(0).copyWithOpel(4),
      );
      expect(thin.consensusTag(cohortSize: 100), 'DEL');
      // Neither window has enough: null (static category stays).
      expect(
        const CourseTagVotes(
          del: 3,
          total: 3,
          recent: CourseTagVotes(del: 2, total: 2),
        ).consensusTag(cohortSize: 100),
        isNull,
      );
    });

    test('snapshot parses cohortSize and recent counts', () {
      final snap = LearnedTagsSnapshot.fromMap({
        'campus': 'goa',
        'updatedAt': 1,
        'cohortSize': 400,
        'courses': {
          'cs f301': {
            'DEL': 30,
            'total': 30,
            'recent': {'OPEL': 21, 'total': 21},
          },
        },
      });
      expect(snap.courses['CS F301']!.recent!.opel, 21);
      expect(snap.consensusTag('CS F301'), 'OPEL');
      final back = LearnedTagsSnapshot.fromMap(snap.toMap());
      expect(back.cohortSize, 400);
      expect(back.courses['CS F301']!.recent!.total, 21);
    });
  });
}

extension on CourseTagVotes {
  CourseTagVotes copyWithOpel(int n) => CourseTagVotes(opel: n, total: n);
}

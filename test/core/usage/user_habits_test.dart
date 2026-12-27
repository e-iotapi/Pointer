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
          return (status: 200, body: '{"updated":60}', etag: null);
        }
        gets++;
        return (
          status: 200,
          body: jsonEncode({
            'campus': 'goa',
            'updatedAt': 1000,
            'courses': {
              'HSS F222': {
                'CORE': 0,
                'DEL': 2,
                'HUEL': 9,
                'OPEL': 1,
                'total': 12,
              },
            },
          }),
          etag: null,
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
    expect(snap1!.majorityTag('hss f222'), 'HUEL');
    expect(snap2!.majorityTag('HSS F222'), 'HUEL');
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
        return (status: 200, body: '{}', etag: null);
      },
    );
    final h = UserHabits(
      get: (k) => disk[k],
      put: (k, v) => disk[k] = v,
      feed: feed,
      scores: scores,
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
}

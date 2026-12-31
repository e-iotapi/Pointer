import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/cache/cache_first.dart';
import 'package:cgpa_calculator/core/contrib/leaderboard_store.dart';
import 'package:cgpa_calculator/core/heads/heads.dart' show skipWorkerUntil;
import 'package:cgpa_calculator/core/resources/resource_store.dart';
import 'package:cgpa_calculator/core/reviews/review_store.dart';
import 'package:cgpa_calculator/core/roles/maintain_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/shared_feed/worker_http.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('shared_feed_test');
    Hive.init(dir.path);
    await openSharedCache();
    await openResources();
  });
  setUp(() async {
    skipWorkerUntil = null;
    await sharedCacheBox?.clear();
    await Hive.box(resourcesBoxName).clear();
  });
  tearDownAll(() async {
    skipWorkerUntil = null;
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  group('SharedFeed', () {
    test('sends Bearer token, caches ETag, and handles 304', () async {
      final seen = <({String url, Map<String, String> headers})>[];
      var calls = 0;
      final feed = SharedFeed(
        url: 'https://worker.example.com/',
        token: () async => 'tok-123',
        online: () => true,
        send: ({
          required method,
          required url,
          required headers,
          body,
          keepalive = false,
        }) async {
          calls++;
          seen.add((url: url, headers: headers));
          if (calls == 1) {
            return (
              status: 200,
              body: jsonEncode({
                'v': 2,
                'updatedAt': '2026-12-27T10:00:00.000Z',
                'nested': {'addedAt': '2026-12-26T00:00:00.000Z'},
              }),
              etag: '"resources:goa:2"',
              marker: '2',
            );
          }
          return (
            status: 304,
            body: '',
            etag: '"resources:goa:2"',
            marker: calls == 2 ? '2' : null,
          );
        },
      );

      final first = await feed.shared('resources', 'goa');
      final second = await feed.shared('resources', 'goa');

      expect(first, isNotNull);
      expect(first!.marker, '2');
      expect(first.data['v'], 2);
      expect(
        first.data['updatedAt'],
        DateTime.parse('2026-12-27T10:00:00.000Z').millisecondsSinceEpoch,
      );
      expect(
        (first.data['nested'] as Map)['addedAt'],
        DateTime.parse('2026-12-26T00:00:00.000Z').millisecondsSinceEpoch,
      );
      expect(second, equals(first));
      // A 304 that names no marker: the copy is still the one saved as 2.
      expect((await feed.shared('resources', 'goa'))!.marker, '2');
      expect(seen[0].url, 'https://worker.example.com/shared/resources/goa');
      expect(seen[0].headers['Authorization'], 'Bearer tok-123');
      expect(seen[0].headers.containsKey('If-None-Match'), isFalse);
      expect(seen[1].headers['If-None-Match'], '"resources:goa:2"');
    });

    test('returns null cleanly when disabled, offline, or missing token', () async {
      var calls = 0;
      Future<WorkerResponse> spy({
        required String method,
        required String url,
        required Map<String, String> headers,
        String? body,
        bool keepalive = false,
      }) async {
        calls++;
        return (status: 200, body: '{}', etag: null, marker: null);
      }

      expect(
        await SharedFeed(url: '', send: spy, token: () async => 't').getJson('/x'),
        isNull,
      );
      expect(
        await SharedFeed(
          url: 'https://w.test',
          send: spy,
          token: () async => 't',
          online: () => false,
        ).getJson('/x'),
        isNull,
      );
      expect(
        await SharedFeed(
          url: 'https://w.test',
          send: spy,
          token: () async => null,
          online: () => true,
        ).getJson('/x'),
        isNull,
      );
      expect(calls, 0);
    });

    test('backs off after 401/403/502 and timeout without hammering', () async {
      for (final status in [401, 403, 502]) {
        var now = DateTime.utc(2026, 12, 27, 10);
        var calls = 0;
        final feed = SharedFeed(
          url: 'https://w.test',
          token: () async => 'tok',
          online: () => true,
          now: () => now,
          send: ({
            required method,
            required url,
            required headers,
            body,
            keepalive = false,
          }) async {
            calls++;
            return (status: status, body: 'err', etag: null, marker: null);
          },
        );
        expect(await feed.getJson('/shared/leaderboard/goa'), isNull);
        expect(await feed.getJson('/shared/leaderboard/goa'), isNull);
        expect(calls, 1, reason: 'status $status should back off');
        now = now.add(const Duration(minutes: 2));
        expect(await feed.getJson('/shared/leaderboard/goa'), isNull);
        expect(calls, 2);
      }

      var timedOutCalls = 0;
      final timeoutFeed = SharedFeed(
        url: 'https://w.test',
        token: () async => 'tok',
        online: () => true,
        timeout: const Duration(milliseconds: 20),
        send: ({
          required method,
          required url,
          required headers,
          body,
          keepalive = false,
        }) async {
          timedOutCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return (status: 200, body: '{}', etag: null, marker: null);
        },
      );
      expect(await timeoutFeed.getJson('/shared/resources/goa'), isNull);
      expect(await timeoutFeed.getJson('/shared/resources/goa'), isNull);
      expect(timedOutCalls, 1);
    });

    test('respects skipWorkerUntil unless ignoreSkipWorker is true', () async {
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
          return (status: 200, body: '{"ok":true}', etag: null, marker: null);
        },
      );
      skipWorkerUntil = DateTime.now().add(const Duration(minutes: 2));
      expect(await feed.getJson('/shared/resources/goa'), isNull);
      expect(calls, 0);
      expect(
        await feed.getJson('/analytics/summary?days=30', ignoreSkipWorker: true),
        {'ok': true},
      );
      expect(calls, 1);
    });

    test('postJson sends keepalive and JSON content type', () async {
      bool? gotKeepalive;
      String? gotContentType;
      String? gotBody;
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
          gotKeepalive = keepalive;
          gotContentType = headers['Content-Type'];
          gotBody = body;
          return (status: 202, body: '{}', etag: null, marker: null);
        },
      );
      final status = await feed.postJson('/t', {'events': []}, keepalive: true);
      expect(status, 202);
      expect(gotKeepalive, isTrue);
      expect(gotContentType, 'application/json');
      expect(gotBody, '{"events":[]}');
    });
  });

  group('Store Worker-first integration', () {
    SharedFeed fakeFeed(Map<String, Object?> Function(String url) respond) =>
        SharedFeed(
          url: 'https://w.test',
          token: () async => 'tok',
          online: () => true,
          send: ({
            required method,
            required url,
            required headers,
            body,
            keepalive = false,
          }) async => (
            status: 200,
            body: jsonEncode(respond(url)),
            etag: '"e1"',
            marker: null,
          ),
        );

    SharedFeed failingFeed() => SharedFeed(
      url: 'https://w.test',
      token: () async => 'tok',
      online: () => true,
      send: ({
        required method,
        required url,
        required headers,
        body,
        keepalive = false,
      }) async => (status: 502, body: 'upstream error', etag: null, marker: null),
    );

    test('ResourceStore reads from Worker and falls back on 502', () async {
      final db = FakeFirebaseFirestore();
      final roles = RoleStore(db, me: 'f20240001@goa.bits-pilani.ac.in', myName: 'A');
      final workerStore = ResourceStore(
        roles,
        feed: fakeFeed(
          (_) => {
            'v': 4,
            'links': {
              'r1': {
                'title': 'Worker Notes',
                'url': 'https://example.com',
                'department': 'CS',
                'addedAt': '2026-12-27T10:00:00.000Z',
                'approved': true,
              },
            },
          },
        ),
      );
      final rows = await workerStore.department('goa', 'CS');
      expect(rows.map((r) => r.title), ['Worker Notes']);

      await Hive.box(resourcesBoxName).clear();
      await db.collection('resourceVersions').doc('goa').set({
        'v': 5,
        'links': {
          'r2': {
            'title': 'Firestore Notes',
            'url': 'https://example.org',
            'department': 'CS',
            'addedAt': 1000,
            'approved': true,
          },
        },
      });
      final fbStore = ResourceStore(roles, feed: failingFeed());
      final fbRows = await fbStore.department('goa', 'CS');
      expect(fbRows.map((r) => r.title), ['Firestore Notes']);
    });

    test('LeaderboardStore reads from Worker and falls back on 502', () async {
      final db = FakeFirebaseFirestore();
      final rows = await LeaderboardStore(
        db,
        feed: fakeFeed(
          (_) => {
            'p': {'alice': 10, 'bob': 25},
            'tags': {'bob': 'CS'},
          },
        ),
      ).of('goa');
      expect(rows.first, (username: 'bob', points: 25, tag: 'CS'));

      await sharedCacheBox?.clear();
      await db.collection('leaderboard').doc('goa').set({
        'p': {'carol': 7},
      });
      final fb = await LeaderboardStore(db, feed: failingFeed()).of('goa');
      expect(fb.single.username, 'carol');
    });

    test('ReviewStore.index reads from Worker and falls back on 502', () async {
      final db = FakeFirebaseFirestore();
      final idx = await ReviewStore(
        db,
        uid: 'u1',
        feed: fakeFeed(
          (_) => {
            'c': {
              'CS F111': {'count': 3, 'starSum': 12, 'recommendCount': 2},
            },
          },
        ),
      ).index('goa');
      expect(idx['CS F111']?.count, 3);

      await sharedCacheBox?.clear();
      await db.collection('reviewIndex').doc('goa').set({
        'c': {
          'CS F211': {'count': 1, 'starSum': 5, 'recommendCount': 1},
        },
      });
      final fb = await ReviewStore(db, uid: 'u1', feed: failingFeed()).index('goa');
      expect(fb['CS F211']?.count, 1);
    });

    // The Worker can be a minute or two behind the head. Each store keeps the
    // marker of the copy it was served, so it asks again until they match.
    final stores = <String, Future<Object> Function(FakeFirebaseFirestore, SharedFeed)>{
      'ResourceStore': (db, feed) async {
        final roles = RoleStore(db, me: 'f20240001@goa.bits-pilani.ac.in', myName: 'A');
        final rows = await ResourceStore(roles, feed: feed).department('goa', 'CS');
        return rows.single.title;
      },
      'LeaderboardStore': (db, feed) async =>
          (await LeaderboardStore(db, feed: feed).of('goa')).single.username,
      'ReviewStore.index': (db, feed) async =>
          (await ReviewStore(db, uid: 'u1', feed: feed).index('goa')).keys.single,
    };
    for (final MapEntry(key: name, value: open) in stores.entries) {
      test('$name keeps the marker it was served, not the one it expected', () async {
        final db = FakeFirebaseFirestore();
        await db.collection('heads').doc('goa').set({
          'v': {'resources': 3, 'leaderboard': 3, 'reviews': 3},
        });
        var calls = 0, v = 1;
        String? marker = '2';
        var word = 'old';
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
                'v': v,
                'links': {
                  'r1': {'title': word, 'url': 'https://example.com', 'department': 'CS'},
                },
                'p': {word: 1},
                'c': {
                  word: {'count': 1, 'starSum': 5, 'recommendCount': 1},
                },
              }),
              etag: null,
              marker: marker,
            );
          },
        );
        expect(await open(db, feed), 'old');
        expect(await open(db, feed), 'old');
        expect(calls, 2, reason: 'a copy behind the head is asked for again');
        (marker, word, v) = ('3', 'new', 2);
        expect(await open(db, feed), 'new');
        expect(await open(db, feed), 'new');
        expect(calls, 3, reason: 'the head\'s own copy is kept');
        // A Worker from before the header proves nothing.
        await sharedCacheBox?.clear();
        await Hive.box(resourcesBoxName).clear();
        (marker, calls) = (null, 0);
        expect(await open(db, feed), 'new');
        expect(await open(db, feed), 'new');
        expect(calls, 2);
      });
    }

    test('MaintainStore.campusOfferings reads schemes from Worker', () async {
      final db = FakeFirebaseFirestore();
      final roles = RoleStore(db, me: 'f20240001@goa.bits-pilani.ac.in', myName: 'A');
      String? gotUrl;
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
          gotUrl = url;
          return (
            status: 200,
            body: jsonEncode({
              'term': '2026-27-1',
              'campus': 'goa',
              'items': [
                {
                  'courseId': 'CS F111',
                  'campus': 'goa',
                  'term': '2026-27-1',
                  'weighted': true,
                  'totalMarks': 100,
                  'components': [],
                  'updatedAt': '2026-12-27T10:00:00.000Z',
                },
              ],
            }),
            etag: '"schemes:goa:2026-27-1:1"',
            marker: null,
          );
        },
      );
      final list = await MaintainStore(
        roles,
        feed: feed,
      ).campusOfferings('goa', '2026-27-1');
      expect(
        gotUrl,
        'https://w.test/shared/schemes/goa?term=2026-27-1',
      );
      expect(list.single.courseId, 'CS F111');
      expect(list.single.updatedAt, greaterThan(0));
    });
  });
}

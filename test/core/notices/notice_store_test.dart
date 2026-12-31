import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/contrib/contributor_store.dart';
import 'package:cgpa_calculator/core/heads/heads.dart';
import 'package:cgpa_calculator/core/live/live_channel.dart';
import 'package:cgpa_calculator/core/live/live_heads.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_feed.dart';
import 'package:cgpa_calculator/core/notices/notice_store.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _FakeChannel implements LiveChannel {
  final _in = StreamController<String>();
  final sent = <Map<String, dynamic>>[];

  @override
  Stream<String> get messages => _in.stream;

  @override
  void send(String frame) =>
      sent.add(jsonDecode(frame) as Map<String, dynamic>);

  @override
  void close() {
    if (!_in.isClosed) _in.close();
  }
}

void main() {
  const me = 'f20230001@goa.bits-pilani.ac.in';
  const pres = 'f20230100@goa.bits-pilani.ac.in';
  late Directory dir;
  late FakeFirebaseFirestore db;
  late Box cache;
  late Box device;
  late List<_FakeChannel> chans;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('notice_store_test_');
    Hive.init(dir.path);
    db = FakeFirebaseFirestore();
    cache = await Hive.openBox('notice_store_cache');
    device = await Hive.openBox('notice_store_dev');
    chans = [];
    LiveHeads.start(
      'goa',
      () async => 'tok',
      baseUrl: 'https://worker.test',
      connect: (_, _) async {
        final c = _FakeChannel();
        chans.add(c);
        return c;
      },
      retry: (_) => Duration.zero,
    );
    await pumpEventQueue();
  });

  tearDown(() async {
    LiveHeads.stop();
    await cache.close();
    await device.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('broadcast', () {
    test('uses Worker /shared/notices/<campus> with Bearer token and ETag/304',
        () async {
      final calls = <({String url, String token, String? etag})>[];
      var headVer = 1;
      var status = 200;
      var etag = '"notices:goa:1"';
      var title = 'First';

      final store = NoticeStore(
        db,
        me: me,
        myName: 'Alice',
        cache: cache,
        device: device,
        idToken: () async => 'jwt-123',
        workerUrl: 'https://worker.test/',
        headLoader: (_) async => Head(v: {'notices': headVer}),
        httpGet: (url, {required token, etag}) async {
          calls.add((url: url, token: token, etag: etag));
          if (status == 304) return (status: 304, body: '', etag: etag, marker: '$headVer');
          return (
            status: status,
            etag: '"notices:goa:$headVer"',
            marker: '$headVer',
            body: jsonEncode({
              'items': {
                'aaaaaaaa1': {
                  'title': title,
                  'body': 'Body',
                  'dept': 'all',
                  'kind': 'news',
                  'by': {'email': pres, 'name': 'Pres'},
                  'at': '2026-12-27T10:00:00Z',
                  'until': '2027-01-27T10:00:00Z',
                },
              },
            }),
          );
        },
      );

      final first = await store.broadcast('goa');
      expect(first.single.title, 'First');
      expect(calls.single.url, 'https://worker.test/shared/notices/goa');
      expect(calls.single.token, 'jwt-123');
      expect(calls.single.etag, isNull);

      // Same head version within headMaxAge -> cache hit, no extra HTTP call.
      final second = await store.broadcast('goa');
      expect(second.single.title, 'First');
      expect(calls.length, 1);

      // Marker moves -> sends If-None-Match; 304 keeps cached copy.
      headVer = 2;
      status = 304;
      final third = await store.broadcast('goa');
      expect(third.single.title, 'First');
      expect(calls.length, 2);
      expect(calls.last.etag, etag);

      // Marker moves again with 200 -> updates cached copy.
      headVer = 3;
      status = 200;
      title = 'Updated';
      final fourth = await store.broadcast('goa');
      expect(fourth.single.title, 'Updated');
      expect(calls.length, 3);
      expect(store.peekBroadcast('goa').single.title, 'Updated');
    });

    test('keeps the marker of the copy it got: behind, unsaid or a 304, it asks again', () async {
      var headVer = 5;
      var reply = (status: 200, marker: '4' as String?, title: 'Old');
      var calls = 0;
      final store = NoticeStore(
        db,
        me: me,
        myName: 'Alice',
        cache: cache,
        device: device,
        idToken: () async => 'jwt',
        workerUrl: 'https://worker.test',
        headLoader: (_) async => Head(v: {'notices': headVer}),
        httpGet: (_, {required token, etag}) async {
          calls++;
          return (
            status: reply.status,
            etag: '"e"',
            marker: reply.marker,
            body: jsonEncode({
              'items': {
                'aaaaaaaa1': {'title': reply.title, 'body': '', 'dept': 'all'},
              },
            }),
          );
        },
      );
      Object? saved() => (jsonDecode(cache.get('notices|goa') as String) as Map)['ver'];

      // The Worker is a minute behind the head: shown, and asked for again.
      expect((await store.broadcast('goa')).single.title, 'Old');
      expect(saved(), '4');
      // Its copy is still the same one.
      reply = (status: 304, marker: '4', title: '');
      expect((await store.broadcast('goa')).single.title, 'Old');
      expect((calls, saved()), (2, '4'));
      // A Worker from before the header says nothing: a 304 leaves the marker.
      reply = (status: 304, marker: null, title: '');
      await store.broadcast('goa');
      expect((calls, saved()), (3, '4'));
      // It caught up: saved under the new marker, and not asked for again.
      reply = (status: 200, marker: '5', title: 'New');
      expect((await store.broadcast('goa')).single.title, 'New');
      expect((calls, saved()), (4, '5'));
      expect((await store.broadcast('goa')).single.title, 'New');
      expect(calls, 4);
      // A new copy without a marker is shown but proves nothing.
      headVer = 6;
      reply = (status: 200, marker: null, title: 'Newer');
      expect((await store.broadcast('goa')).single.title, 'Newer');
      expect(saved(), isNull);
      await store.broadcast('goa');
      expect(calls, 6);
    });

    test('falls back to warm cache when Worker fails', () async {
      var headVer = 1;
      var fail = false;
      final store = NoticeStore(
        db,
        me: me,
        myName: 'Alice',
        cache: cache,
        device: device,
        idToken: () async => 'jwt',
        workerUrl: 'https://worker.test',
        headLoader: (_) async => Head(v: {'notices': headVer}),
        httpGet: (_, {required token, etag}) async {
          if (fail) return (status: 502, body: 'bad gateway', etag: null, marker: null);
          return (
            status: 200,
            etag: '"e1"',
            marker: '1',
            body: jsonEncode({
              'items': {
                'aaaaaaaa1': {'title': 'Cached', 'body': '', 'dept': 'all'},
              },
            }),
          );
        },
      );

      expect((await store.broadcast('goa')).single.title, 'Cached');
      headVer = 2;
      fail = true;
      expect((await store.broadcast('goa')).single.title, 'Cached');
    });

    test('falls back to Firestore when Worker URL is unset', () async {
      await db.collection('notices').doc('goa').set({
        'items': {
          'bbbbbbbb1': {
            'title': 'From FS',
            'body': 'Fallback',
            'dept': 'all',
            'kind': 'alert',
            'by': {'email': pres, 'name': 'Pres'},
          },
        },
        'k': 'bbbbbbbb1',
        'auditId': 'seed1',
      });
      final store = NoticeStore(
        db,
        me: me,
        myName: 'Alice',
        cache: cache,
        device: device,
        workerUrl: '',
        headLoader: (_) async => const Head(v: {'notices': 1}),
      );
      final items = await store.broadcast('goa');
      expect(items.single.title, 'From FS');
      expect(items.single.kind, NoticeKind.alert);
    });
  });

  group('inbox', () {
    test('skips Firestore when counter is null/0/unchanged; reads when moved or forced',
        () async {
      await db.collection('inbox').doc(me).collection('items').doc('item0001').set({
        'title': 'Approved',
        'body': 'Welcome',
        'kind': 'request',
        'ref': 'contributorRequests/goa|ELEC|$me',
        'by': {'email': pres, 'name': 'Pres'},
        'at': Timestamp.fromDate(DateTime.utc(2026, 12, 27, 10)),
        'until': Timestamp.fromDate(DateTime.utc(2027, 1, 27, 10)),
      });
      final store = NoticeStore(
        db,
        me: me,
        myName: 'Alice',
        cache: cache,
        device: device,
      );

      // No counter yet -> 0 reads.
      expect(await store.inbox(), isEmpty);
      // Counter 0 -> 0 reads.
      await NoticeFeed.setLiveInboxSeen(me, 0, device);
      expect(await store.inbox(), isEmpty);
      // Counter moves to 1 -> reads Firestore and records counter.
      await NoticeFeed.setLiveInboxSeen(me, 1, device);
      final loaded = await store.inbox();
      expect(loaded.single.title, 'Approved');
      expect(device.get(inboxCounterKey(me)), 1);

      // Add a second item while counter stays 1 -> cached, no re-read.
      await db.collection('inbox').doc(me).collection('items').doc('item0002').set({
        'title': 'Second',
        'body': '',
        'kind': 'request',
        'ref': 'contributorRequests/goa|ELEC|$me',
        'by': {'email': pres, 'name': 'Pres'},
        'at': Timestamp.fromDate(DateTime.utc(2026, 12, 27, 11)),
        'until': Timestamp.fromDate(DateTime.utc(2027, 1, 27, 11)),
      });
      expect((await store.inbox()).length, 1);

      // force: true reads immediately.
      final forced = await store.inbox(force: true);
      expect(forced.map((n) => n.id).toList(), ['item0002', 'item0001']);
    });
  });

  group('post and remove', () {
    test('a non-int counter in the device box reads as none, not a crash',
        () async {
      final store = NoticeStore(
        db,
        me: me,
        myName: 'Alice',
        cache: cache,
        device: device,
      );
      await device.put(inboxLiveKey(me), '3');
      await device.put(inboxCounterKey(me), 2.0);
      expect(await store.inbox(), isEmpty);
    });

    test('post and remove write atomic batch with audit and head bump', () async {
      final roles = RoleStore(db, me: pres, myName: 'Pres');
      final store = NoticeStore.fromRoles(
        roles,
        cache: cache,
        device: device,
        now: () => DateTime.utc(2026, 12, 27, 12),
      );
      final k = await store.post(
        'goa',
        title: 'Exam notice',
        body: 'Midsem schedule updated.',
        dept: 'ELEC',
        kind: NoticeKind.alert,
        prio: NoticePriority.high,
        buttons: const [NoticeButton(label: 'Calendar', route: '/calendar')],
      );
      expect(noticeKeyRe.hasMatch(k), isTrue);

      final doc = (await db.collection('notices').doc('goa').get()).data()!;
      expect(doc['k'], k);
      final auditId = doc['auditId'] as String;
      expect((await db.collection('audit').doc(auditId).get()).exists, isTrue);
      final items = doc['items'] as Map;
      final it = items[k] as Map;
      expect(it['title'], 'Exam notice');
      expect(it['dept'], 'ELEC');
      expect(it['kind'], 'alert');
      expect(it['prio'], 'high');
      expect(it['by'], {'email': pres, 'name': 'Pres'});
      expect(it['btn'], [
        {'label': 'Calendar', 'route': '/calendar'},
      ]);
      final head = (await db.collection('heads').doc('goa').get()).data()!;
      expect((head['v'] as Map)['notices'], 1);
      expect(chans.single.sent.last, {
        't': 'poke',
        'path': 'notices',
        'campuses': ['goa'],
      });

      await store.remove('goa', k);
      final after = (await db.collection('notices').doc('goa').get()).data()!;
      expect((after['items'] as Map).containsKey(k), isFalse);
      final headAfter = (await db.collection('heads').doc('goa').get()).data()!;
      expect((headAfter['v'] as Map)['notices'], 2);
    });
  });

  group('ContributorStore inbox staging', () {
    test('approve, decline, and revoke(reason:) stage matching inbox docs and pokeInbox',
        () async {
      final roles = RoleStore(db, me: pres, myName: 'Pres');
      final contrib = ContributorStore(roles);
      final req = ContributorRequest(
        email: me,
        name: 'Alice',
        campus: 'goa',
        dept: 'ELEC',
        status: RequestStatus.pending,
        createdAt: 1,
      );
      await db.collection('contributorRequests').doc(req.id).set(req.toMap());

      await contrib.approve(req);
      final approvedReq =
          (await db.collection('contributorRequests').doc(req.id).get()).data()!;
      final approveAudit = approvedReq['auditId'] as String;
      final approveInbox =
          (await db.collection('inbox').doc(me).collection('items').doc(approveAudit).get())
              .data()!;
      expect(approveInbox['kind'], 'request');
      expect(approveInbox['ref'], 'contributorRequests/${req.id}');
      expect(approveInbox['by'], {'email': pres, 'name': 'Pres'});
      expect(
        chans.single.sent,
        contains(equals({'t': 'pokeInbox', 'email': me})),
      );

      // Revoke with >200 char reason -> clamped to 200 on request and inbox.
      final g = Grant(
        role: GrantRole.contributor,
        campus: 'goa',
        scope: 'goa',
        dept: 'ELEC',
        email: me,
        name: 'Alice',
        active: true,
        expiresAt: contributorUntil,
      );
      final longReason = 'r' * 250;
      chans.single.sent.clear();
      await contrib.revoke(g, reason: longReason);
      final grantDoc = (await db.collection('grants').doc(g.id).get()).data()!;
      final revokeAudit = grantDoc['auditId'] as String;
      final withdrawnReq =
          (await db.collection('contributorRequests').doc(req.id).get()).data()!;
      expect(withdrawnReq['status'], 'withdrawn');
      expect((withdrawnReq['reason'] as String).length, 200);
      final revokeInbox =
          (await db.collection('inbox').doc(me).collection('items').doc(revokeAudit).get())
              .data()!;
      expect(revokeInbox['title'], 'Contributor access removed');
      expect((revokeInbox['body'] as String).length, 200);
      expect(revokeInbox['ref'], 'contributorRequests/${req.id}');
      expect(
        chans.single.sent,
        contains(equals({'t': 'pokeInbox', 'email': me})),
      );

      // Decline with reason.
      chans.single.sent.clear();
      await db.collection('contributorRequests').doc(req.id).set({
        ...req.toMap(),
        'status': 'pending',
      });
      await contrib.decline(req, reason: 'Please add a sample link');
      final declinedReq =
          (await db.collection('contributorRequests').doc(req.id).get()).data()!;
      final declineAudit = declinedReq['auditId'] as String;
      final declineInbox =
          (await db.collection('inbox').doc(me).collection('items').doc(declineAudit).get())
              .data()!;
      expect(declineInbox['title'], 'Contributor request declined');
      expect(declineInbox['body'], 'Please add a sample link');
      expect(declineInbox['ref'], 'contributorRequests/${req.id}');
      expect(
        chans.single.sent,
        contains(equals({'t': 'pokeInbox', 'email': me})),
      );
    });
  });
}

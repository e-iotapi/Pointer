import 'dart:io';

import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_feed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory dir;
  late Box device;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('notice_feed_test_');
    Hive.init(dir.path);
    device = await Hive.openBox('notice_feed_dev');
  });

  tearDown(() async {
    await device.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('seenIds, markSeen, markAllSeen persist in deviceBox with cap 100',
      () async {
    expect(NoticeFeed.seenIds(device), isEmpty);
    await NoticeFeed.markSeen('n1', device);
    await NoticeFeed.markAllSeen(['n1', 'n2', 'n3'], device);
    expect(NoticeFeed.seenIds(device), {'n1', 'n2', 'n3'});

    await NoticeFeed.markAllSeen([for (var i = 0; i < 120; i++) 'id$i'], device);
    final ids = NoticeFeed.seenIds(device);
    expect(ids.length, 100);
    expect(ids.contains('id119'), isTrue);
    expect(ids.contains('n1'), isFalse);
  });

  test('inboxAt and inbox counter helpers round-trip', () async {
    expect(NoticeFeed.inboxAt(device), isNull);
    await NoticeFeed.setInboxAt(12345, device);
    expect(NoticeFeed.inboxAt(device), 12345);

    const email = 'f20230001@goa.bits-pilani.ac.in';
    expect(NoticeFeed.liveInboxSeen(email, device), isNull);
    await NoticeFeed.setLiveInboxSeen(email, 2, device);
    expect(NoticeFeed.liveInboxSeen(email, device), 2);
    expect(device.get(inboxCounterKey(email)), isNull);

    await NoticeFeed.markInboxFetched(email, 3, device);
    expect(device.get(inboxLiveKey(email)), 3);
    expect(device.get(inboxCounterKey(email)), 3);
  });

  test('unseen filters expired/seen/wrong-dept, orders inbox first then newest, caps at 3', () {
    final now = DateTime.utc(2026, 12, 27, 12);
    final future = DateTime.utc(2027, 1, 20, 12);
    final past = DateTime.utc(2026, 12, 20, 12);

    final inbox = [
      NoticeItem(
        id: 'i_old',
        title: 'Old inbox',
        body: '',
        kind: NoticeKind.request,
        fromInbox: true,
        at: DateTime.utc(2026, 12, 25),
        until: future,
      ),
      NoticeItem(
        id: 'i_new',
        title: 'New inbox',
        body: '',
        kind: NoticeKind.request,
        fromInbox: true,
        at: DateTime.utc(2026, 12, 27),
        until: future,
      ),
      NoticeItem(
        id: 'i_seen',
        title: 'Seen inbox',
        body: '',
        kind: NoticeKind.request,
        fromInbox: true,
        at: DateTime.utc(2026, 12, 27, 11),
        until: future,
      ),
    ];
    final broadcast = [
      NoticeItem(
        id: 'b_oldest',
        title: 'Oldest broadcast',
        body: '',
        dept: 'all',
        at: DateTime.utc(2026, 12, 24),
        until: future,
        campus: 'goa',
      ),
      NoticeItem(
        id: 'b_newest',
        title: 'Newest broadcast',
        body: '',
        dept: 'CS',
        at: DateTime.utc(2026, 12, 27, 11),
        until: future,
        campus: 'goa',
      ),
      NoticeItem(
        id: 'b_other_dept',
        title: 'ELEC only',
        body: '',
        dept: 'ELEC',
        at: DateTime.utc(2026, 12, 27, 11, 30),
        until: future,
        campus: 'goa',
      ),
      NoticeItem(
        id: 'b_expired',
        title: 'Expired',
        body: '',
        dept: 'all',
        at: DateTime.utc(2026, 12, 27, 11, 45),
        until: past,
        campus: 'goa',
      ),
      NoticeItem(
        id: 'i_new', // duplicate id should not overwrite inbox copy
        title: 'Duplicate broadcast',
        body: '',
        dept: 'all',
        at: DateTime.utc(2026, 12, 27, 11, 50),
        until: future,
        campus: 'goa',
      ),
    ];

    final out = NoticeFeed.unseen(
      inbox: inbox,
      broadcast: broadcast,
      campus: 'goa',
      userDepts: const ['MATH', 'CS'],
      seen: const {'i_seen'},
      now: now,
    );
    expect(out.map((n) => n.id).toList(), ['i_new', 'i_old', 'b_newest']);
    expect(out.first.fromInbox, isTrue);
  });
}

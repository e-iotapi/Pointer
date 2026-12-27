import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('safeNoticeButton', () {
    test('accepts valid internal routes and https links', () {
      expect(
        safeNoticeButton(const NoticeButton(label: 'Root', route: '/')),
        isNotNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(label: 'Add a link', route: '/more/contribute/add'),
        )?.route,
        '/more/contribute/add',
      );
      expect(
        safeNoticeButton(
          const NoticeButton(
            label: 'Docs',
            url: 'https://example.com/path?a=1#x',
          ),
        )?.url,
        'https://example.com/path?a=1#x',
      );
    });

    test('rejects invalid labels, schemes, traversal, query routes, and XOR', () {
      expect(
        safeNoticeButton(const NoticeButton(label: '   ', route: '/')),
        isNull,
      );
      expect(
        safeNoticeButton(NoticeButton(label: 'a' * 25, route: '/')),
        isNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(
            label: 'Both',
            route: '/home',
            url: 'https://example.com',
          ),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(const NoticeButton(label: 'Neither')),
        isNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(label: 'HTTP', url: 'http://example.com'),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(label: 'JS', url: 'javascript:alert(1)'),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(label: 'Query', route: '/more/contribute?a=1'),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(label: 'DoubleSlash', route: '//evil.com'),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(
          const NoticeButton(label: 'Dots', route: '/more/../admin'),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(
          NoticeButton(label: 'TooLong', route: '/${'a' * 81}'),
        ),
        isNull,
      );
      expect(
        safeNoticeButton(
          NoticeButton(
            label: 'LongUrl',
            url: 'https://example.com/${'a' * 500}',
          ),
        ),
        isNull,
      );
    });
  });

  group('parseNoticeDate', () {
    test('parses DateTime, epoch ms, ISO-8601, Timestamp, and seconds map', () {
      final dt = DateTime.utc(2026, 12, 27, 12, 0);
      expect(parseNoticeDate(dt), dt);
      expect(parseNoticeDate(dt.millisecondsSinceEpoch), dt);
      expect(parseNoticeDate(dt.toIso8601String()), dt);
      expect(parseNoticeDate(Timestamp.fromDate(dt)), dt);
      expect(
        parseNoticeDate({
          'seconds': dt.millisecondsSinceEpoch ~/ 1000,
          'nanoseconds': 0,
        }),
        dt,
      );
      expect(parseNoticeDate('not-a-date'), isNull);
      expect(parseNoticeDate(null), isNull);
    });
  });

  group('NoticeItem.fromMap', () {
    test('tolerates partial maps and filters unsafe buttons', () {
      final n = NoticeItem.fromMap('abc12345', {
        'title': '  Hello  ',
        'body': 'World',
        'dept': 'CS',
        'kind': 'unknown_kind',
        'prio': 'unknown_prio',
        'btn': [
          {'label': 'Bad', 'url': 'http://insecure.example'},
          {'label': 'One', 'route': '/more/resources'},
          {'label': 'Two', 'url': 'https://example.com/a'},
          {'label': 'Three', 'route': '/settings'},
        ],
        'at': '2026-12-27T10:00:00Z',
        'until': '2027-01-27T10:00:00Z',
      }, campus: 'goa');
      expect(n, isNotNull);
      expect(n!.title, 'Hello');
      expect(n.kind, NoticeKind.news);
      expect(n.prio, NoticePriority.normal);
      expect(n.buttons.map((b) => b.label), ['One', 'Two']);
      expect(n.campus, 'goa');
      expect(NoticeItem.fromMap('x', 'not-a-map'), isNull);
      expect(NoticeItem.fromMap('x', {'title': '   '}), isNull);
    });

    test('round-trips through toMap', () {
      final orig = NoticeItem(
        id: 'notice01',
        title: 'Update',
        body: 'New timetable is live.',
        dept: 'all',
        kind: NoticeKind.update,
        prio: NoticePriority.high,
        buttons: const [NoticeButton(label: 'Open', route: '/calendar')],
        by: const NoticeAuthor(email: 'a@goa.bits-pilani.ac.in', name: 'Alice'),
        at: DateTime.utc(2026, 12, 27, 10),
        until: DateTime.utc(2027, 1, 10, 10),
        campus: 'goa',
      );
      final back = NoticeItem.fromMap(orig.id, orig.toMap());
      expect(back?.title, orig.title);
      expect(back?.body, orig.body);
      expect(back?.dept, orig.dept);
      expect(back?.kind, orig.kind);
      expect(back?.prio, orig.prio);
      expect(back?.buttons.single.route, '/calendar');
      expect(back?.by.email, orig.by.email);
      expect(back?.at, orig.at);
      expect(back?.until, orig.until);
      expect(back?.campus, orig.campus);
    });
  });

  group('showsNotice', () {
    final now = DateTime.utc(2026, 12, 27, 12);
    final future = DateTime.utc(2027, 1, 10, 12);
    final past = DateTime.utc(2026, 12, 26, 12);

    test('dual-degree aware department filtering and expiry', () {
      final allCampus = NoticeItem(
        id: 'a1',
        title: 'All',
        body: '',
        dept: 'all',
        until: future,
        campus: 'goa',
      );
      final csOnly = NoticeItem(
        id: 'a2',
        title: 'CS',
        body: '',
        dept: 'CS',
        until: future,
        campus: 'goa',
      );
      final mathOnly = NoticeItem(
        id: 'a3',
        title: 'MATH',
        body: '',
        dept: 'MATH',
        until: future,
        campus: 'goa',
      );
      final elecOnly = NoticeItem(
        id: 'a4',
        title: 'ELEC',
        body: '',
        dept: 'ELEC',
        until: future,
        campus: 'goa',
      );
      final expired = NoticeItem(
        id: 'a5',
        title: 'Old',
        body: '',
        dept: 'all',
        until: past,
        campus: 'goa',
      );
      final atNow = NoticeItem(
        id: 'a6',
        title: 'Now',
        body: '',
        dept: 'all',
        until: now,
        campus: 'goa',
      );
      final inbox = NoticeItem(
        id: 'i1',
        title: 'Approved',
        body: '',
        kind: NoticeKind.request,
        fromInbox: true,
        until: future,
      );

      expect(showsNotice(allCampus, 'goa', const ['CS'], now: now), isTrue);
      expect(showsNotice(allCampus, 'pilani', const ['CS'], now: now), isFalse);
      expect(showsNotice(csOnly, 'goa', const ['MATH', 'CS'], now: now), isTrue);
      expect(
        showsNotice(mathOnly, 'goa', const ['MATH', 'CS'], now: now),
        isTrue,
      );
      expect(
        showsNotice(elecOnly, 'goa', const ['MATH', 'CS'], now: now),
        isFalse,
      );
      expect(showsNotice(expired, 'goa', const ['CS'], now: now), isFalse);
      expect(showsNotice(atNow, 'goa', const ['CS'], now: now), isFalse);
      expect(showsNotice(inbox, 'pilani', const [], now: now), isTrue);
    });
  });
}

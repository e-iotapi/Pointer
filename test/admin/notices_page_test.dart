// Stage 2 PR 2B: Controls › Notices (AdminNoticesPage) and the postNotices
// answers of MyRoles.may / reach, which mirror `mayNotify` in
// firestore/rules/17_notices.rules.
import 'dart:async';

import 'package:cgpa_calculator/admin/notices.dart';
import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/notices/notice_store.dart';
import 'package:cgpa_calculator/core/roles/capabilities.dart';
import 'package:cgpa_calculator/core/roles/role_defs.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/roles.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/shared/widgets/pill_button.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerMail = 'owner@example.com';
const _goa = 'f20240001@goa.bits-pilani.ac.in';
const _admin = 'f20200001@pilani.bits-pilani.ac.in';
final _far = DateTime.now().add(const Duration(days: 100));

Grant _grant(GrantRole role, String email, String campus, String scope) =>
    Grant(
      role: role,
      email: email,
      name: 'N',
      campus: campus,
      scope: scope,
      active: true,
      expiresAt: _far,
      roleId: role == GrantRole.custom ? 'r' : null,
    );

MyRoles _owner() => const MyRoles(email: _ownerMail, owner: true);
MyRoles _adminRoles() => MyRoles(
  email: _admin,
  grants: [_grant(GrantRole.admin, _admin, 'all', 'all')],
);
MyRoles _president(String dept, {String email = _goa}) =>
    MyRoles(email: email, grants: [_grant(GrantRole.dept, email, 'goa', dept)]);
MyRoles _cr() => MyRoles(
  email: _goa,
  grants: [_grant(GrantRole.course, _goa, 'goa', 'CS F211')],
  defs: RoleDefs({
    ...RoleDefs.defaults().byId,
    'cr': RoleDef(
      id: 'cr',
      name: 'Course manager',
      tag: 'CR',
      caps: {...RoleDefs.defaults()['cr']!.caps, Capability.postNotices},
      termDays: 183,
      builtin: true,
    ),
  }),
);
MyRoles _custom(
  List<String> noticeDepts, {
  String email = _goa,
  String campus = 'goa',
  String dept = 'all',
  Set<Capability> caps = const {Capability.postNotices},
}) => MyRoles(
  email: email,
  defs: RoleDefs({
    ...RoleDefs.defaults().byId,
    'r': RoleDef(
      id: 'r',
      name: 'Notices lead',
      tag: 'ROLE',
      caps: caps,
      termDays: 100,
      builtin: false,
      campus: campus,
      dept: dept,
      noticeDepts: noticeDepts,
    ),
  }),
  custom: _grant(GrantRole.custom, email, campus, 'role'),
);

void main() {
  group('postNotices parity with mayNotify', () {
    const c = Capability.postNotices;

    test('owner and admin: every campus, whole campus and every dept', () {
      for (final me in [_owner(), _adminRoles()]) {
        expect(me.reach(c), hasLength(1));
        expect(me.reach(c).single.campus, 'all');
        expect(me.may(c, campus: 'hyderabad', scope: 'all'), isTrue);
        expect(me.may(c, campus: 'goa', scope: 'CS'), isTrue);
      }
    });

    test('a president: own campus and department only, never all', () {
      final me = _president('CS');
      expect(me.reach(c).single.campus, 'goa');
      expect(me.reach(c).single.dept, 'CS');
      expect(me.may(c, campus: 'goa', scope: 'CS'), isTrue);
      expect(me.may(c, campus: 'goa', scope: 'ME'), isFalse);
      expect(me.may(c, campus: 'goa', scope: 'all'), isFalse);
      expect(me.may(c, campus: 'pilani', scope: 'CS'), isFalse);
      // deptOf('all') is GEN: an electives president must not read as all.
      expect(_president('GEN').may(c, campus: 'goa', scope: 'all'), isFalse);
    });

    test('a CR never posts, even with the row ticked', () {
      expect(_cr().may(c), isFalse);
      expect(_cr().reach(c), isEmpty);
    });

    test('a custom role reaches its noticeDepts on its own campus', () {
      final all = _custom(const ['all'], campus: 'all');
      expect(all.reach(c).single.campus, 'goa');
      expect(all.reach(c).single.dept, isNull);
      expect(all.may(c, campus: 'goa', scope: 'all'), isTrue);
      expect(all.may(c, campus: 'goa', scope: 'ME'), isTrue);
      expect(all.may(c, campus: 'pilani', scope: 'ME'), isFalse);

      final some = _custom(const ['CS', 'ELEC']);
      expect([for (final r in some.reach(c)) r.dept], ['CS', 'ELEC']);
      expect(some.may(c, campus: 'goa', scope: 'CS'), isTrue);
      expect(some.may(c, campus: 'goa', scope: 'ME'), isFalse);
      expect(some.may(c, campus: 'goa', scope: 'all'), isFalse);

      final none = _custom(const []);
      expect(none.reach(c), isEmpty);
      expect(none.may(c), isFalse);
      expect(none.reachesControls, isFalse);
    });

    test('Open as a custom role keeps its noticeDepts', () {
      final role = _custom(const ['CS']).roleDefs['r']!;
      final lens = ViewAs(role).roles;
      expect([for (final r in lens.reach(c)) r.dept], ['CS']);
    });
  });

  group('AdminNoticesPage', () {
    late FakeFirebaseFirestore db;

    setUp(() {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.physicalSize = const Size(800, 3600);
      view.devicePixelRatio = 1;
      db = FakeFirebaseFirestore();
    });

    tearDown(() {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.resetPhysicalSize();
      view.resetDevicePixelRatio();
      myRoles.value = MyRoles.none;
      viewAs.value = null;
    });

    Future<void> open(
      WidgetTester t,
      MyRoles me, {
      NoticeStore? with_,
      Telemetry? sink,
    }) async {
      myRoles.value = me;
      final store =
          with_ ??
          NoticeStore(
            db,
            me: me.email,
            myName: 'Me',
            roles: RoleStore(db, me: me.email, myName: 'Me'),
            headLoader: (_) async => null,
          );
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          theme: AppPalette.light.materialTheme,
          home: AdminNoticesPage(store: store, sink: sink),
        ),
      );
      await t.pumpAndSettle();
    }

    // Fields in page order: title, message, button label, button link.
    const fields = {
      'Timetable is out': 0,
      'What students should know': 1,
      'Open timetable': 2,
      '/calendar or https://…': 3,
    };
    Finder field(String hint) => find.byType(TextField).at(fields[hint]!);

    Future<void> type(WidgetTester t, String hint, String text) async {
      await t.enterText(field(hint), text);
      await t.pump();
    }

    Future<void> post(WidgetTester t) async {
      // A snack bar from the last try would sit over the button.
      t
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await t.pumpAndSettle();
      await t.tap(find.text('Post notice'));
      await t.pumpAndSettle();
      if (find.text('Post').evaluate().isNotEmpty) {
        await t.tap(find.text('Post'));
        await t.pumpAndSettle();
      }
    }

    Future<Map<String, dynamic>> items(String campus) async =>
        ((await db.collection('notices').doc(campus).get()).data()?['items']
                as Map?)
            ?.cast<String, dynamic>() ??
        {};

    testWidgets('the owner posts to all campuses at once', (t) async {
      await open(t, _owner());
      expect(find.text('All campuses'), findsOneWidget);
      expect(find.text('Whole campus'), findsOneWidget);
      await t.tap(find.text('All campuses'));
      await t.pump();
      await type(t, 'Timetable is out', 'Hello');
      await post(t);
      for (final c in ['goa', 'hyderabad', 'pilani']) {
        final it = (await items(c)).values.single as Map;
        expect(it['title'], 'Hello', reason: c);
        expect(it['dept'], 'all', reason: c);
        expect(it['kind'], 'news', reason: c);
      }
      expect(
        find.textContaining('Posted to Goa, Hyderabad, Pilani'),
        findsOneWidget,
      );
    });

    testWidgets('leaving after a post never emits form_abandoned', (t) async {
      final sink = _NameSink();
      await open(t, _owner(), sink: sink);
      await type(t, 'Timetable is out', 'Hello');
      await post(t);
      expect(sink.names, contains('notice_posted'));
      await type(t, 'Timetable is out', 'Draft after posting');
      await t.pumpWidget(const SizedBox()); // disposes the page
      expect(sink.names, isNot(contains('form_abandoned')));
    });

    testWidgets('leaving without a post emits form_abandoned', (t) async {
      final sink = _NameSink();
      await open(t, _owner(), sink: sink);
      await type(t, 'Timetable is out', 'Hello');
      await t.pumpWidget(const SizedBox());
      expect(sink.names, ['form_abandoned']);
    });

    testWidgets('an admin reaches every campus too', (t) async {
      await open(t, _adminRoles());
      expect(find.text('All campuses'), findsOneWidget);
      expect(find.text('Whole campus'), findsOneWidget);
    });

    testWidgets('a president posts only to their department', (t) async {
      await open(t, _president('CS'));
      expect(find.text('All campuses'), findsNothing);
      expect(find.text('Whole campus'), findsNothing);
      expect(find.text('Computer Science'), findsOneWidget);
      expect(find.text('Mechanical'), findsNothing);
      await type(t, 'Timetable is out', 'Lab moved');
      await post(t);
      final it = (await items('goa')).values.single as Map;
      expect(it['dept'], 'CS');
      expect((it['by'] as Map)['email'], _goa);
    });

    testWidgets('a custom role sees only its noticeDepts', (t) async {
      await open(t, _custom(const ['CS', 'ELEC']));
      expect(find.text('Whole campus'), findsNothing);
      expect(find.text('Computer Science'), findsOneWidget);
      expect(find.text('Electronics'), findsOneWidget);
      expect(find.text('Mechanical'), findsNothing);

      await open(t, _custom(const ['all']));
      expect(find.text('Whole campus'), findsOneWidget);
      expect(find.text('Mechanical'), findsOneWidget);
      expect(find.text('All campuses'), findsNothing);

      await open(t, _custom(const []));
      expect(find.text('You may not post notices.'), findsOneWidget);
    });

    testWidgets('kinds never offer request', (t) async {
      await open(t, _owner());
      for (final k in ['News', 'Update', 'Alert']) {
        expect(find.text(k), findsOneWidget);
      }
      expect(find.text('Request'), findsNothing);
    });

    testWidgets('title, message and button are checked before posting', (
      t,
    ) async {
      await open(t, _owner());
      await post(t);
      expect(find.text('Enter a title'), findsOneWidget);
      expect(await items('goa'), isEmpty);

      await type(t, 'Timetable is out', 'x' * 61);
      expect(find.text('At most 60 characters'), findsOneWidget);
      await type(t, 'Timetable is out', 'Fine');

      await type(t, 'Open timetable', 'Open');
      expect(find.text('Add a link for the button'), findsOneWidget);
      await type(t, '/calendar or https://…', 'http://example.com');
      expect(find.textContaining('an https:// link'), findsOneWidget);
      await post(t);
      expect(await items('goa'), isEmpty);

      await type(t, 'Open timetable', '');
      expect(find.text('Name the button'), findsOneWidget);
      await type(t, 'Open timetable', 'Open');
      await type(t, '/calendar or https://…', '/calendar');
      expect(find.text('Name the button'), findsNothing);
      await post(t);
      final it = (await items('goa')).values.single as Map;
      expect(it['btn'], [
        {'label': 'Open', 'route': '/calendar'},
      ]);
    });

    testWidgets('the message is capped at 400 characters', (t) async {
      await open(t, _owner());
      await type(t, 'What students should know', 'y' * 450);
      final f = t.widget<TextField>(field('What students should know'));
      expect(f.maxLength, 400);
      expect(f.controller!.text.length, 400);
    });

    testWidgets('3 months is 89 days, under the rules\' 90-day cap', (t) async {
      expect(noticeDurations.last, (89, '3 months'));
      await open(t, _owner());
      await type(t, 'Timetable is out', 'Long one');
      await t.tap(find.text('3 months'));
      await t.pump();
      await t.tap(find.text('High'));
      await t.tap(find.text('Alert'));
      await t.pump();
      await post(t);
      final it = (await items('goa')).values.single as Map;
      final until = (it['until'] as Timestamp).toDate();
      final days = until.difference(DateTime.now()).inHours / 24;
      expect(days, closeTo(89, 0.1));
      expect(it['prio'], 'high');
      expect(it['kind'], 'alert');
    });

    testWidgets('Preview shows the notice popup', (t) async {
      await open(t, _owner());
      await type(t, 'Timetable is out', 'Preview me');
      await type(t, 'What students should know', 'Body text');
      await t.tap(find.text('Preview'));
      await t.pumpAndSettle();
      expect(find.text('Preview me'), findsWidgets);
      expect(find.text('Dismiss'), findsOneWidget);
      await t.tap(find.text('Dismiss'));
      await t.pumpAndSettle();
      expect(find.text('Dismiss'), findsNothing);
      expect(await items('goa'), isEmpty);
    });

    group('Remove matches noticeMoved', () {
      Future<void> seed() async {
        Map<String, Object?> item(String dept, String by) => {
          'title': 'T $dept $by',
          'body': '',
          'dept': dept,
          'kind': 'news',
          'by': {'email': by, 'name': 'Someone'},
          'at': Timestamp.now(),
          'until': Timestamp.fromDate(_far),
        };
        await db.collection('notices').doc('goa').set({
          'items': {
            'aaaaaaaa1': item('all', 'other@goa.bits-pilani.ac.in'),
            'aaaaaaaa2': item('CS', 'other@goa.bits-pilani.ac.in'),
            'aaaaaaaa3': item('ME', _goa),
            'aaaaaaaa4': item('ME', 'other@goa.bits-pilani.ac.in'),
          },
        });
      }

      int removes() =>
          find.widgetWithText(PillButton, 'Remove').evaluate().length;

      testWidgets('a president: own department and own notices, not all', (
        t,
      ) async {
        await seed();
        await open(t, _president('CS'));
        expect(find.text('T all other@goa.bits-pilani.ac.in'), findsOneWidget);
        expect(removes(), 2);
        final row = find.ancestor(
          of: find.text('T CS other@goa.bits-pilani.ac.in'),
          matching: find.byType(Row),
        );
        await t.tap(
          find.descendant(of: row.first, matching: find.text('Remove')),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Remove').last);
        await t.pumpAndSettle();
        expect((await items('goa')).keys, isNot(contains('aaaaaaaa2')));
        expect((await items('goa')).keys, contains('aaaaaaaa1'));
      });

      testWidgets('a custom CS role cannot remove a whole-campus notice', (
        t,
      ) async {
        await seed();
        await open(t, _custom(const ['CS']));
        // Its CS notice and its own ME one; neither the `all` nor others' ME.
        expect(removes(), 2);
        await open(
          t,
          _custom(const ['CS'], email: 'f20240002@goa.bits-pilani.ac.in'),
        );
        expect(removes(), 1);
      });

      testWidgets('owner and whole-campus custom role remove any', (t) async {
        await seed();
        await open(t, _owner());
        expect(removes(), 4);
        await open(t, _custom(const ['all']));
        expect(removes(), 4);
      });
    });

    group('audit nits', () {
      testWidgets('an over-long label is not also called a bad link', (
        t,
      ) async {
        await open(t, _owner());
        await type(t, 'Open timetable', 'x' * (noticeButtonLabelMax + 1));
        await type(t, '/calendar or https://…', '/calendar');
        expect(
          find.text('At most $noticeButtonLabelMax characters'),
          findsOneWidget,
        );
        expect(find.textContaining('an https:// link'), findsNothing);
      });

      testWidgets('no reach: the list is never loaded', (t) async {
        final store = _SlowStore(db, _cr().email);
        await open(t, _cr(), with_: store);
        expect(find.text('You may not post notices.'), findsOneWidget);
        expect(store.calls, isEmpty);
      });

      testWidgets('a late failure for a campus left behind is not shown', (
        t,
      ) async {
        final store = _SlowStore(db, _ownerMail);
        myRoles.value = _owner();
        await t.pumpWidget(
          MaterialApp(
            theme: AppPalette.light.materialTheme,
            home: AdminNoticesPage(store: store),
          ),
        );
        await t.pump();
        final first = store.calls.single;
        final other = first == 'goa' ? 'hyderabad' : 'goa';
        await t.tap(find.text(other == 'goa' ? 'Goa' : 'Hyderabad'));
        await t.pump();
        expect(store.calls, [first, other]);
        store.pending[other]!.complete(const []);
        await t.pump();
        store.pending[first]!.completeError(StateError('offline'));
        await t.pumpAndSettle();
        expect(find.textContaining('Could not load notices'), findsNothing);
        expect(find.text('No notices up on this campus.'), findsOneWidget);
      });
    });
  });
}

/// Records which campuses were read and lets the test settle each read.
class _SlowStore extends NoticeStore {
  _SlowStore(super.db, String me)
    : super(me: me, myName: 'Me', headLoader: (_) async => null);

  final calls = <String>[];
  final pending = <String, Completer<List<NoticeItem>>>{};

  @override
  Future<List<NoticeItem>> broadcast(String campus) {
    calls.add(campus);
    return (pending[campus] = Completer<List<NoticeItem>>()).future;
  }
}

/// Keeps the name of each telemetry event, without a feed or timers.
class _NameSink extends Telemetry {
  final names = <String>[];

  @override
  void record(String event, String name, {Map<String, Object?>? props}) =>
      names.add(name);
}

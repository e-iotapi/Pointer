import 'dart:convert';

import 'package:cgpa_calculator/core/diag/error_log.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('ring buffer caps at 30 events and flushes with keepalive: true', () async {
    String? sentUrl;
    String? sentBody;
    bool? sentKeepalive;
    void Function()? onHidden;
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
        sentUrl = url;
        sentBody = body;
        sentKeepalive = keepalive;
        return (status: 202, body: '{}', etag: null, marker: null);
      },
    );
    final t = Telemetry(
      feed: feed,
      online: () => true,
      meta: () => {
        'app_channel': 'staging',
        'platform': 'web',
        'batch': '2024',
        'prog': 'A7',
      },
      registerHidden: (cb) => onHidden = cb,
    );

    for (var i = 0; i < 35; i++) {
      t.action('step_$i');
    }
    expect(t.bufferedCount, 30);

    await t.flush();
    t.stop();

    expect(sentUrl, 'https://w.test/t');
    expect(sentKeepalive, isTrue);
    final decoded = jsonDecode(sentBody!) as Map<String, dynamic>;
    final events = decoded['events'] as List;
    expect(events.length, 30);
    expect((events.first as Map)['name'], 'step_5');
    expect((events.last as Map)['name'], 'step_34');
    expect(decoded['batch'], '2024');
    expect(decoded['prog'], 'A7');
    expect(decoded['app_channel'], 'staging');
    expect(decoded['platform'], 'web');

    // Page-hide hook flushes pending events.
    t.screenView('/marks');
    expect(t.bufferedCount, 1);
    onHidden!.call();
    await Future<void>.delayed(Duration.zero);
    expect(t.bufferedCount, 0);
    t.stop();
  });

  test('strips PII keys, emails, long strings, and rejects bad names', () async {
    Map<String, dynamic>? decoded;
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
        decoded = jsonDecode(body!) as Map<String, dynamic>;
        return (status: 202, body: '{}', etag: null, marker: null);
      },
    );
    final t = Telemetry(
      feed: feed,
      online: () => true,
      meta: () => const {'app_channel': 'stable', 'platform': 'web'},
      registerHidden: (_) {},
    );

    t.record('invalid_type', 'ok');
    t.record('action', 'bad name with spaces');
    t.action('valid_event', props: {
      'email': 'student@goa.bits-pilani.ac.in',
      'uid': 'secret-uid',
      'userName': 'Alice',
      'grade': 'A',
      'marks': 95,
      'score': 9.1,
      'token': 'abc',
      'auth': 'xyz',
      'secret': 'shh',
      'pass': 'pw',
      'contact': 'x@example.com',
      'longText': 'a' * 121,
      'view': 'month',
      'count': 3,
      'ok': true,
    });
    await t.flush();
    t.stop();

    final events = decoded!['events'] as List;
    expect(events.length, 1);
    final props = (events.single as Map)['props'] as Map;
    expect(props, {'view': 'month', 'count': 3, 'ok': true});
  });

  test('drops silently when offline or Worker URL is empty', () async {
    var calls = 0;
    final offlineFeed = SharedFeed(
      url: 'https://w.test',
      token: () async => 'tok',
      online: () => false,
      send: ({
        required method,
        required url,
        required headers,
        body,
        keepalive = false,
      }) async {
        calls++;
        return (status: 202, body: '{}', etag: null, marker: null);
      },
    );
    final tOffline = Telemetry(
      feed: offlineFeed,
      online: () => false,
      registerHidden: (_) {},
    );
    tOffline.action('tap');
    await tOffline.flush();
    tOffline.stop();
    expect(tOffline.bufferedCount, 0);
    expect(calls, 0);

    final disabledFeed = SharedFeed(url: '');
    final tDisabled = Telemetry(feed: disabledFeed, registerHidden: (_) {});
    tDisabled.action('tap');
    expect(tDisabled.bufferedCount, 0);
  });

  test('telemetryRouteName redacts ids, queries and emails', () {
    expect(telemetryRouteName('/reviews/CS%20F211?tab=all'), '/reviews/id');
    expect(telemetryRouteName('/resources/BIO%20F111'), '/resources/id');
    expect(telemetryRouteName('/more/reviews/CS F211/x'), '/more/reviews/id');
    expect(telemetryRouteName('/course/CS%20F111'), '/course/id');
    expect(
      telemetryRouteName('/user/f20240001@goa.bits-pilani.ac.in'),
      'redacted',
    );
    // Route patterns: only `:param` segments are replaced.
    expect(
      telemetryRouteName('/more/reviews/:id', pattern: true),
      '/more/reviews/id',
    );
    expect(
      telemetryRouteName('/more/resources/upload', pattern: true),
      '/more/resources/upload',
    );
    expect(telemetryRouteName(null), 'unknown');
  });

  testWidgets('attachTelemetryRouter sends one redacted screen_view per '
      'route change', (tester) async {
    final t = _RecordingTelemetry();
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const SizedBox.shrink(),
          routes: [
            GoRoute(
              path: 'reviews/:id',
              pageBuilder: (_, _) =>
                  const NoTransitionPage(child: SizedBox.shrink()),
            ),
          ],
        ),
      ],
    );
    attachTelemetryRouter(router, sink: t);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/home/reviews/CS%20F211?tab=1');
    await tester.pumpAndSettle();
    router.go('/home/reviews/CS%20F342'); // same screen: not counted again
    await tester.pumpAndSettle();
    router.go('/home');
    await tester.pumpAndSettle();
    expect(
      [for (final e in t.events) '${e.event} ${e.name}'],
      [
        'screen_view /home',
        'screen_view /home/reviews/id',
        'screen_view /home',
      ],
    );
    router.go('/home/reviews/CS%20F342');
    await tester.pumpAndSettle();
    expect(errorLog.route, '/home/reviews/id'); // where an error happened
  });

  test('funnel helpers send only safe, allowlisted props', () {
    final t = _RecordingTelemetry();
    TelemetryFunnels.erpImportStarted(t);
    TelemetryFunnels.erpImportCompleted(courseCount: 5, sink: t);
    TelemetryFunnels.reviewSubmitted(
      isEdit: true,
      hasText: false,
      hasProfessor: true,
      sink: t,
    );
    TelemetryFunnels.resourceSubmitted(sink: t);
    TelemetryFunnels.resourceSubmitted(
      linkCount: 2,
      scope: 'Course',
      direct: false,
      sink: t,
    );
    TelemetryFunnels.contributorApplied(t);
    TelemetryFunnels.gradesExported(sink: t);
    TelemetryFunnels.gradesheetImageSaved(t);
    TelemetryFunnels.noticePosted(kind: 'alert', campusCount: 3, sink: t);
    TelemetryFunnels.calendarViewed('Week', t);
    TelemetryFunnels.courseOpened(sink: t);
    TelemetryFunnels.betaChannelToggled(enabled: true, sink: t);
    final byName = {for (final e in t.events) e.name: e};
    expect(byName.keys, [
      'erp_import_started',
      'erp_import_completed',
      'review_submitted',
      'resource_submitted',
      'contributor_applied',
      'grades_exported',
      'gradesheet_image_saved',
      'notice_posted',
      'calendar_view',
      'course_open',
      'beta_channel_toggled',
    ]);
    expect(byName['erp_import_completed']!.props, {'courses': 5});
    final review = byName['review_submitted']!;
    expect(review.event, 'funnel');
    expect(review.props, {
      'edit': true,
      'text': false,
      'prof': true,
      'source': 'organic',
      'gate_on': false,
      'text_bucket': 'empty',
      'course_kind': 'regular',
    });
    for (final k in ['course_id', 'course', 'stars', 'recommend', 'grade']) {
      expect(review.props.containsKey(k), isFalse);
    }
    expect(byName['resource_submitted']!.props, {
      'links': 2,
      'scope': 'course',
      'direct': false,
    });
    expect(byName['grades_exported']!.props, {'format': 'csv'});
    expect(byName['notice_posted']!.props, {'kind': 'alert', 'campuses': 3});
    expect(byName['calendar_view']!.props, {'view': 'week'});
    expect(byName['beta_channel_toggled']!.props, {'enabled': true});
  });
}

SharedFeed _enabledFeed() => SharedFeed(
  url: 'https://w.test',
  token: () async => 'tok',
  online: () => true,
  send: ({
    required method,
    required url,
    required headers,
    body,
    keepalive = false,
  }) async => (status: 202, body: '{}', etag: null, marker: null),
);

/// Keeps each event as it would be sent (props scrubbed), without timers.
class _RecordingTelemetry extends Telemetry {
  _RecordingTelemetry()
    : super(feed: _enabledFeed(), online: () => true, registerHidden: (_) {});

  final events = <TelemetryEvent>[];

  @override
  void record(String event, String name, {Map<String, Object?>? props}) =>
      events.add((event: event, name: name, props: scrubTelemetryProps(props)));
}

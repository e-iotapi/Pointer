import 'dart:convert';

import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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
        return (status: 202, body: '{}', etag: null);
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
        return (status: 202, body: '{}', etag: null);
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
        return (status: 202, body: '{}', etag: null);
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

  test('TelemetryNavigatorObserver redacts dynamic segments and emails', () {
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
      }) async => (status: 202, body: '{}', etag: null),
    );
    final t = Telemetry(
      feed: feed,
      online: () => true,
      registerHidden: (_) {},
    );
    expect(
      telemetryRouteName('/reviews/CS%20F211?tab=all'),
      '/reviews/id',
    );
    expect(
      telemetryRouteName('/resources/BIO%20F111'),
      '/resources/id',
    );
    expect(
      telemetryRouteName('/user/f20240001@goa.bits-pilani.ac.in'),
      'redacted',
    );
    final obs = TelemetryNavigatorObserver(sink: t);
    obs.didPush(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: '/reviews/CS%20F211?x=1'),
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      null,
    );
    // Duplicate push to same normalised route does not double-record.
    obs.didPush(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: '/reviews/CS%20F342'),
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      null,
    );
    expect(t.bufferedCount, 1);
    TelemetryFunnels.calendarViewed('Week', t);
    TelemetryFunnels.erpImportCompleted(courseCount: 5, sink: t);
    expect(t.bufferedCount, 3);
    t.stop();
  });
}

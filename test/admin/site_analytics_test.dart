import 'dart:convert';

import 'package:cgpa_calculator/admin/admin_home.dart';
import 'package:cgpa_calculator/core/analytics/worker_analytics.dart';
import 'package:cgpa_calculator/core/roles/role_store.dart';
import 'package:cgpa_calculator/core/roles/session.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    roleStore = null;
  });

  test('fetchWorkerAnalytics omits empty campus query and parses summary', () async {
    final urls = <String>[];
    final feed = SharedFeed(
      url: 'https://w.test',
      token: () async => 'owner-tok',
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
          body: jsonEncode({
            'days': 30,
            'campus': 'all',
            'totalsByEvent': {'screen_view': 120, 'action': 40, 'error': 2},
            'topScreens': [
              {'name': '/marks', 'count': 80},
            ],
            'topActions': [
              {'name': 'course_open', 'count': 40},
            ],
            'funnels': [
              {'name': 'erp_import_completed', 'count': 12},
            ],
            'errors': [
              {'name': 'sync_timeout', 'count': 2},
            ],
            'dailySeries': [
              {
                'day': '2026-12-27',
                'total': 162,
                'byEvent': {'screen_view': 120},
              },
            ],
          }),
          etag: null,
          marker: null,
        );
      },
    );

    final all = await fetchWorkerAnalytics(days: 30, campus: null, feed: feed);
    final goa = await fetchWorkerAnalytics(days: 120, campus: 'goa', feed: feed);

    expect(urls[0], 'https://w.test/analytics/summary?days=30');
    expect(urls[1], 'https://w.test/analytics/summary?days=90&campus=goa');
    expect(all!.totalEvents, 162);
    expect(all.topScreens.single.name, '/marks');
    expect(all.topActions.single.name, 'course_open');
    expect(all.funnels.single.name, 'erp_import_completed');
    expect(all.errors.single.name, 'sync_timeout');
    expect(goa!.dailySeries.single.day, '2026-12-27');
  });

  testWidgets('SiteAnalytics renders Worker summary rows alongside PeopleCounts', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 3200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    final db = FakeFirebaseFirestore();
    await db.collection('people').doc('p1').set({
      'campus': 'goa',
      'firstSignIn': DateTime.utc(2026, 12, 27, 6).millisecondsSinceEpoch,
      'lastSeen': DateTime.utc(2026, 12, 27, 6).millisecondsSinceEpoch,
    });
    roleStore = RoleStore(db, me: 'owner@example.com', myName: 'Owner');

    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: SiteAnalytics(
          now: DateTime.utc(2026, 12, 27, 6),
          loadWorker: ({int days = 30, String? campus}) async =>
              const WorkerAnalyticsSummary(
                days: 30,
                campus: 'all',
                totalsByEvent: {'screen_view': 100, 'action': 25},
                topScreens: [(name: '/calendar', count: 60)],
                topActions: [(name: 'course_open', count: 25)],
                funnels: [(name: 'review_submitted', count: 8)],
                errors: [(name: 'worker_502', count: 1)],
              ),
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('WORKER TELEMETRY, LAST 30 DAYS'), findsOneWidget);
    expect(find.text('Total events'), findsOneWidget);
    expect(find.text('125'), findsOneWidget);
    expect(find.text('TOP SCREENS'), findsOneWidget);
    expect(find.text('/calendar'), findsOneWidget);
    expect(find.text('TOP ACTIONS'), findsOneWidget);
    expect(find.text('course_open'), findsOneWidget);
    expect(find.text('FUNNELS'), findsOneWidget);
    expect(find.text('review_submitted'), findsOneWidget);
    expect(find.text('ERRORS'), findsOneWidget);
    expect(find.text('worker_502'), findsOneWidget);
  });

  testWidgets('SiteAnalytics falls back cleanly when Worker returns null', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    final db = FakeFirebaseFirestore();
    roleStore = RoleStore(db, me: 'owner@example.com', myName: 'Owner');

    await t.pumpWidget(
      MaterialApp(
        theme: AppPalette.light.materialTheme,
        home: SiteAnalytics(
          now: DateTime.utc(2026, 12, 27, 6),
          loadWorker: ({int days = 30, String? campus}) async => null,
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('USERS'), findsOneWidget);
    expect(find.text('WORKER TELEMETRY, LAST 30 DAYS'), findsNothing);
  });
}

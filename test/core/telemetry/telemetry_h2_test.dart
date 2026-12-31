import 'dart:convert';

import 'package:cgpa_calculator/core/notices/notice.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/telemetry/error_telemetry.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry_hooks.dart';
import 'package:cgpa_calculator/features/reviews/review_form.dart';
import 'package:cgpa_calculator/shared/widgets/notice_popup.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Keys that must never leave the device on any H2 event.
const _banned = {
  'course_id',
  'course',
  'stars',
  'recommend',
  'grade',
  'marks',
  'query',
  'q',
  'text_raw',
  'title',
  'body',
  'email',
  'uid',
};

void _noPii(TelemetryEvent e) {
  for (final k in e.props.keys) {
    expect(_banned.contains(k), isFalse, reason: '${e.name} sent $k');
  }
  for (final v in e.props.values) {
    if (v is String) expect(v.contains('@'), isFalse);
  }
}

void main() {
  test('telemetryRouteName redacts encoded emails too', () {
    expect(telemetryRouteName('/u/a%40b.c'), 'redacted');
    expect(telemetryRouteName('/u/A%40B.C'), 'redacted');
    expect(telemetryRouteName('/u/a@b.c'), 'redacted');
  });

  test('dwellBucket edges', () {
    expect(dwellBucket(const Duration(seconds: 2)), 'lt3s');
    expect(dwellBucket(const Duration(seconds: 3)), '3_15s');
    expect(dwellBucket(const Duration(seconds: 15)), '15_60s');
    expect(dwellBucket(const Duration(seconds: 60)), '60s_plus');
  });

  testWidgets('screen_view carries from and dwell_bucket', (tester) async {
    final t = _RecordingTelemetry();
    var now = DateTime(2026, 1, 1);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const SizedBox.shrink()),
        GoRoute(path: '/calendar', builder: (_, _) => const SizedBox.shrink()),
      ],
    );
    attachTelemetryRouter(router, sink: t, now: () => now);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    now = now.add(const Duration(seconds: 20));
    router.go('/calendar');
    await tester.pumpAndSettle();
    now = now.add(const Duration(seconds: 1));
    router.go('/home');
    await tester.pumpAndSettle();
    expect(t.events[0].props, isEmpty);
    expect(t.events[1].props, {'from': '/home', 'dwell_bucket': '15_60s'});
    expect(t.events[2].props, {'from': '/calendar', 'dwell_bucket': 'lt3s'});
  });

  test('courseKind classifies projects, PS and labs', () {
    expect(courseKind('CS F266', 'Study Project'), 'project');
    expect(courseKind('CS F366', 'Lab Project'), 'project');
    expect(courseKind('CS F376'), 'project');
    expect(courseKind('ECON F491'), 'project');
    expect(courseKind('BITS F421', 'Thesis'), 'project');
    expect(courseKind('CS F999', 'SOP in Systems'), 'project');
    expect(courseKind('BITS F221', 'Practice School I'), 'ps');
    expect(courseKind('BITS F412'), 'ps');
    expect(courseKind('CHEM F110', 'Chemistry Laboratory'), 'lab');
    expect(courseKind('ME F110', 'Workshop Practice'), 'lab');
    expect(courseKind('CS F211', 'Data Structures and Algorithms'), 'regular');
  });

  test('review_submitted and the gate send buckets only, never the review', () {
    final t = _RecordingTelemetry();
    TelemetryFunnels.reviewGateShown(3, t);
    TelemetryFunnels.reviewGateAction('started', t);
    TelemetryFunnels.reviewSubmitted(
      isEdit: false,
      hasText: true,
      hasProfessor: true,
      source: 'gate',
      gateOn: true,
      text: 'x' * 150,
      courseKind: courseKind('CS F266'),
      sink: t,
    );
    TelemetryFunnels.reviewGateAction('completed', t);
    expect(
      [for (final e in t.events) e.name],
      [
        'review_gate_shown',
        'review_gate_action',
        'review_submitted',
        'review_gate_action',
      ],
    );
    expect(t.events[0].props, {'pending': 3});
    expect(t.events[2].props, {
      'edit': false,
      'text': true,
      'prof': true,
      'source': 'gate',
      'gate_on': true,
      'text_bucket': 'medium',
      'course_kind': 'project',
    });
    t.events.forEach(_noPii);
    expect(textBucket(''), 'empty');
    expect(textBucket('ok'), 'short');
    expect(textBucket('x' * 600), 'long');
  });

  test('review form source rides on its route', () {
    const page = ReviewFormPage(courseId: 'CS F211');
    expect(reviewSourceOf(reviewFormRoute(page, source: 'gate')), 'gate');
    expect(reviewSourceOf(MaterialPageRoute(builder: (_) => page)), 'organic');
    expect(reviewSourceOf(null), 'organic');
  });

  test('search_performed sends the query kind, never the query', () {
    final t = _RecordingTelemetry();
    final s = SearchTelemetry('reviews', sink: t);
    s.typed('cs f2', 9);
    s.typed('CS F211', 1);
    s.tapped();
    s.tapped(); // once per query
    s.typed('compilers', 0);
    s.typed('', 0); // cleared unsent: counted untapped
    s.typed('econ', 5);
    s.done();
    expect(
      [for (final e in t.events) e.props],
      [
        {
          'surface': 'reviews',
          'query_kind': 'code',
          'result_bucket': '1_3',
          'tapped': true,
        },
        {
          'surface': 'reviews',
          'query_kind': 'keyword',
          'result_bucket': '0',
          'tapped': false,
        },
        {
          'surface': 'reviews',
          'query_kind': 'dept',
          'result_bucket': '4_plus',
          'tapped': false,
        },
      ],
    );
    final sent = jsonEncode([for (final e in t.events) e.props]);
    for (final raw in ['CS F211', 'compilers', 'econ', 'cs f2']) {
      expect(sent.contains(raw), isFalse);
    }
  });

  test('emergent usage helpers', () {
    final t = _RecordingTelemetry();
    TelemetryFunnels.courseOpened(kind: 'lab', sink: t);
    TelemetryFunnels.professorViewed(kind: 'regular', sink: t);
    TelemetryFunnels.resourceOpened(kind: 'ps', sink: t);
    TelemetryFunnels.formAbandoned('review', hadInput: true, sink: t);
    TelemetryFunnels.erpImportFailed('match', StateError('x'), t);
    TelemetryFunnels.errorCode('auth_err', ArgumentError('a@b.c'), sink: t);
    expect(
      [for (final e in t.events) '${e.event} ${e.name} ${e.props}'],
      [
        'action course_open {course_kind: lab}',
        'action professor_viewed {course_kind: regular}',
        'action resource_opened {course_kind: ps}',
        'action form_abandoned {form: review, had_input: true}',
        'funnel erp_import_failed {stage: match}',
        'error import_err {type: StateError, stage: match}',
        'error auth_err {type: ArgumentError}',
      ],
    );
    t.events.forEach(_noPii);
  });

  test('one session_summary per page hide, counted in memory', () {
    void Function()? hide;
    var now = 0;
    var seen = false;
    final sent = <TelemetryEvent>[];
    final t = _BufferTelemetry(
      sent,
      registerHidden: (cb) => hide = cb,
      nowMs: () => now,
      returning: () => seen,
    );
    t.screenView('/home');
    seen = true; // scored after the first screen: still a first visit
    t.screenView('/calendar');
    t.action('course_open');
    now = 6 * 60000;
    hide!();
    hide!(); // nothing new since: no second summary
    final summaries = [
      for (final e in sent)
        if (e.name == 'session_summary') e,
    ];
    expect(summaries.length, 1);
    expect(summaries.single.props, {
      'screens': 2,
      'actions': 1,
      'duration_bucket': '5_15m',
      'returning': false,
    });
    t.stop();
  });

  test('error capture never throws from the sink', () {
    final oldFlutter = FlutterError.onError;
    final oldAsync = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = oldFlutter;
      PlatformDispatcher.instance.onError = oldAsync;
      resetAnonymousErrorsForTest();
    });
    var presented = 0;
    FlutterError.onError = (_) => presented++;
    PlatformDispatcher.instance.onError = (_, _) => true;
    resetAnonymousErrorsForTest();
    captureAnonymousErrors(sink: _ThrowingTelemetry());
    FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));
    expect(presented, 1);
    expect(
      PlatformDispatcher.instance.onError!(StateError('y'), StackTrace.empty),
      isTrue,
    );
  });

  testWidgets('notice popup counts shown and how it closed', (tester) async {
    final t = _RecordingTelemetry();
    final notice = NoticeItem(
      id: 'n1',
      title: 'Fees due',
      body: 'Pay by Friday',
      kind: NoticeKind.alert,
      prio: NoticePriority.high,
      buttons: const [NoticeButton(label: 'Open', route: '/more')],
    );
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    Future<NoticeButton?> open() =>
        showNoticePopup(ctx, notice: notice, sink: t);
    var f = open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(await f, isNull);
    f = open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect((await f)?.label, 'Open');
    f = open();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5)); // the barrier
    await tester.pumpAndSettle();
    expect(await f, isNull);
    expect(
      [for (final e in t.events) '${e.name} ${e.props}'],
      [
        'notice_shown {kind: alert, prio: high, has_btn: true}',
        'notice_action {action: dismiss_btn, dwell_bucket: lt3s}',
        'notice_shown {kind: alert, prio: high, has_btn: true}',
        'notice_action {action: cta, dwell_bucket: lt3s}',
        'notice_shown {kind: alert, prio: high, has_btn: true}',
        'notice_action {action: dismiss_outside, dwell_bucket: lt3s}',
      ],
    );
    t.events.forEach(_noPii);
    // The admin preview is not counted.
    t.events.clear();
    f = showNoticePopup(ctx, notice: notice, track: false, sink: t);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(t.events, isEmpty);
  });
}

SharedFeed _enabledFeed() => SharedFeed(
  url: 'https://w.test',
  token: () async => 'tok',
  online: () => true,
  send:
      ({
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

/// The real buffer and counters, with what reaches the buffer copied out.
class _BufferTelemetry extends Telemetry {
  _BufferTelemetry(
    this.sent, {
    required super.registerHidden,
    required super.nowMs,
    required super.returning,
  }) : super(feed: _enabledFeed(), online: () => false);

  final List<TelemetryEvent> sent;

  @override
  void record(String event, String name, {Map<String, Object?>? props}) {
    super.record(event, name, props: props);
    sent.add((event: event, name: name, props: scrubTelemetryProps(props)));
  }
}

class _ThrowingTelemetry extends Telemetry {
  _ThrowingTelemetry()
    : super(feed: _enabledFeed(), online: () => true, registerHidden: (_) {});

  @override
  void record(String event, String name, {Map<String, Object?>? props}) =>
      throw StateError('sink down');
}

import 'dart:convert';

import 'package:cgpa_calculator/core/diag/error_log.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/telemetry/error_telemetry.dart';
import 'package:cgpa_calculator/core/telemetry/telemetry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _LeakyError implements Exception {
  @override
  String toString() => 'failed for f20240001@goa.bits-pilani.ac.in';
}

class _Generic<T> implements Exception {}

class _Rec extends Telemetry {
  _Rec()
    : super(feed: SharedFeed(url: 'https://w.test'), registerHidden: (_) {});

  final events = <TelemetryEvent>[];

  @override
  void record(String event, String name, {Map<String, Object?>? props}) =>
      events.add((event: event, name: name, props: scrubTelemetryProps(props)));
}

void main() {
  test('safeErrorType keeps only the bare class name', () {
    expect(safeErrorType(_LeakyError()), '_LeakyError');
    expect(safeErrorType(_Generic<Map<String, int>>()), '_Generic');
    expect(safeErrorType(StateError('uid=abc123')), 'StateError');
    expect(safeErrorType(() {}), 'Object'); // closure types are not identifiers
  });

  group('captureAnonymousErrors', () {
    late void Function(String text, String stack) throwInWindow;
    late FlutterExceptionHandler? oldFlutter;
    final t = _Rec();
    final reports = <Map<String, Object?>>[];

    void capture({Telemetry? sink}) => captureAnonymousErrors(
      sink: sink ?? t,
      log: ErrorLog(
        url: 'https://logs.test',
        send:
            (_, body) =>
                reports.add((jsonDecode(body) as Map).cast<String, Object?>()),
      ),
      listen: (run) => throwInWindow = run,
    );

    setUp(() {
      oldFlutter = FlutterError.onError;
      t.events.clear();
      reports.clear();
      resetAnonymousErrorsForTest();
    });
    tearDown(() {
      FlutterError.onError = oldFlutter;
      resetAnonymousErrorsForTest();
    });

    test('counts and reports a Flutter error, then passes it on', () {
      final seen = <FlutterErrorDetails>[];
      FlutterError.onError = seen.add;
      capture();
      capture(sink: _Rec()); // idempotent: not chained twice

      final details = FlutterErrorDetails(
        exception: _LeakyError(),
        stack: StackTrace.fromString('#0 a (package:x/marks_page.dart:12:3)'),
      );
      FlutterError.onError!(details);

      expect(seen.single, same(details));
      expect(
        [for (final e in t.events) '${e.event} ${e.name} ${e.props}'],
        ['error flutter_error {type: _LeakyError}'],
      );
      expect(reports.single, containsPair('code', 'flutter_error'));
      // Its text is free, so only its class goes.
      expect(reports.single['message'], "Instance of '_LeakyError'");
      expect(reports.single['stack'], 'marks_page.dart:12:3');
      expect('${t.events}$reports', isNot(contains('bits-pilani')));
    });

    test('counts but does not report a silent Flutter error', () {
      FlutterError.onError = (_) {};
      capture();
      FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('x'), silent: true),
      );
      expect(t.events, hasLength(1));
      expect(reports, isEmpty);
    });

    test('counts and reports an error nothing caught', () {
      capture();
      throwInWindow(
        "TypeError: \"Alice\": type 'String' is not a subtype of type 'int'",
        'Error: Alice at a (https://p.test/calculator/main.dart.js:133:19)',
      );
      throwInWindow('minified:a8: Alice', 'main.dart.js:1:1');
      expect(
        [for (final e in t.events) '${e.name} ${e.props}'],
        ['async_error {type: TypeError}', 'async_error {type: Object}'],
      );
      expect(reports.first, {
        'code': 'async_error',
        'message': "TypeError: type 'String' is not a subtype of type 'int'",
        'stack': 'main.dart.js:133:19',
        'channel': 'local',
        'build': 'dev',
      });
      expect('${t.events}$reports', isNot(contains('Alice')));
    });

    test('ignores errors of browser extensions and other scripts', () {
      capture();
      throwInWindow('Error: x', 'at a (chrome-extension://abc/content.js:1:2)');
      throwInWindow('Script error.', '');
      expect(t.events, isEmpty);
      expect(reports, isEmpty);
    });
  });
}

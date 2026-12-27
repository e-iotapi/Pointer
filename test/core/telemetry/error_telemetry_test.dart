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

  test('chains both handlers once and sends only the type', () {
    final oldFlutter = FlutterError.onError;
    final oldAsync = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = oldFlutter;
      PlatformDispatcher.instance.onError = oldAsync;
      resetAnonymousErrorsForTest();
    });

    final flutterSeen = <FlutterErrorDetails>[];
    final asyncSeen = <Object>[];
    FlutterError.onError = flutterSeen.add;
    PlatformDispatcher.instance.onError = (e, _) {
      asyncSeen.add(e);
      return true;
    };

    final t = _Rec();
    resetAnonymousErrorsForTest();
    captureAnonymousErrors(sink: t);
    captureAnonymousErrors(sink: _Rec()); // idempotent: not chained twice

    final details = FlutterErrorDetails(
      exception: _LeakyError(),
      stack: StackTrace.current,
    );
    FlutterError.onError!(details);
    final handled = PlatformDispatcher.instance.onError!(
      _Generic<String>(),
      StackTrace.current,
    );

    expect(flutterSeen.single, same(details));
    expect(asyncSeen.single, isA<_Generic<String>>());
    expect(handled, isTrue);
    expect(
      [for (final e in t.events) '${e.event} ${e.name} ${e.props}'],
      [
        'error flutter_error {type: _LeakyError}',
        'error async_error {type: _Generic}',
      ],
    );
    final sent = t.events.toString();
    expect(sent, isNot(contains('@')));
    expect(sent, isNot(contains('bits-pilani')));
    expect(sent, isNot(contains('.dart'))); // no stack frames
  });

  test(
    'an unhandled async error stays unhandled without a previous handler',
    () {
      final oldAsync = PlatformDispatcher.instance.onError;
      final oldFlutter = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = oldFlutter;
        PlatformDispatcher.instance.onError = oldAsync;
        resetAnonymousErrorsForTest();
      });
      PlatformDispatcher.instance.onError = null;
      resetAnonymousErrorsForTest();
      final t = _Rec();
      captureAnonymousErrors(sink: t);
      expect(
        PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
        isFalse,
      );
      expect(t.events.single.props, {'type': 'StateError'});
    },
  );
}

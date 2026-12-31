import 'dart:convert';
import 'dart:io';

import 'package:cgpa_calculator/core/diag/error_log.dart';
import 'package:cgpa_calculator/core/env/app_env.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';
import 'package:cgpa_calculator/core/platform/browser_stub.dart' as stub;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

String textOf(void Function() run) {
  try {
    run();
  } on Object catch (e) {
    return messageShape('$e');
  }
  return 'nothing thrown';
}

void main() {
  final sent = <(String, String)>[];
  ErrorLog log({String url = 'https://logs.test'}) => ErrorLog(
    url: url,
    build: '0123456789ab',
    send: (to, body) => sent.add((to, body)),
  );
  Map<String, Object?> body(int i) =>
      (jsonDecode(sent[i].$2) as Map).cast<String, Object?>();

  setUp(sent.clear);
  tearDown(() => stub.stubChannel = null);

  test('messages and stacks take the shapes the Worker gives them', () {
    final cases =
        jsonDecode(
              File('server/test/fixtures/log_shape.json').readAsStringSync(),
            )
            as Map;
    for (final [raw as String, want as String] in cases['messages'] as List) {
      expect(messageShape(raw), want, reason: raw);
    }
    for (final [raw as String, want as String] in cases['stacks'] as List) {
      expect(stackFrames(raw), want, reason: raw);
    }
  });

  test('real errors lose the name and the mark', () {
    expect(
      textOf(() => double.parse('Alice 91.5')),
      'FormatException: Invalid double',
    );
    expect(textOf(() => jsonDecode('Alice 91')), startsWith('FormatException'));
    expect(textOf(() => jsonDecode('Alice 91')), isNot(contains('Alice')));
    expect(textOf(() => throw StateError('Alice 91')), 'StateError');
    expect(
      textOf(
        () =>
            throw FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
              message: 'Alice may not read users/abc',
            ),
      ),
      'FirebaseException cloud_firestore/permission-denied',
    );
  });

  test('sends the six fields and nothing about the person', () {
    stub.stubChannel = AppChannel.beta;
    log()
      ..route = '/more/reviews/id'
      ..report('async_error', 'Bad state: Alice', 'at main.dart.js:133:19');
    expect(sent.single.$1, 'https://logs.test/e');
    expect(body(0), {
      'code': 'async_error',
      'message': 'StateError',
      'stack': 'main.dart.js:133:19',
      'route': '/more/reviews/id',
      'channel': 'beta',
      'build': '0123456789ab',
    });
  });

  test('leaves the route out before the first screen', () {
    log().report('flutter_error', 'Bad state: x', '');
    expect(body(0).keys, isNot(contains('route')));
  });

  test('sends an error once and three a session', () {
    final l = log();
    for (final line in [1, 1, 2, 3, 4]) {
      l.report('async_error', 'Bad state: x', 'main.dart.js:$line:1');
    }
    expect(
      [for (var i = 0; i < sent.length; i++) body(i)['stack']],
      ['main.dart.js:1:1', 'main.dart.js:2:1', 'main.dart.js:3:1'],
    );
  });

  test('does nothing without a Worker address', () {
    log(url: '').report('async_error', 'Bad state: x', '');
    ErrorLog(
      send: (_, _) => fail('a build without POINTER_LOG_URL sent an error'),
    ).report('async_error', 'Bad state: x', '');
    expect(sent, isEmpty);
  });

  test('a beacon that fails is swallowed and not tried again', () {
    var tries = 0;
    final l = ErrorLog(
      url: 'https://logs.test',
      send: (_, _) {
        tries++;
        throw StateError('blocked');
      },
    );
    for (var i = 0; i < 3; i++) {
      l.report('async_error', 'Bad state: x', '');
    }
    expect(tries, 1);
  });

  test('names the build that is running', () {
    expect(logChannel(), 'local');
    stub.stubChannel = AppChannel.stable;
    expect(logChannel(), 'stable');
    expect(logChannel(AppEnv.staging), 'staging');
    expect(logChannel(AppEnv.emulator), 'local');
  });
}

/// What broke on a device, for the `pointer-logs` Worker
/// (docs/topics/01_topology_and_env.md): the kind of error and where in the
/// code, never whose it was or what they typed.
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/env/app_env.dart';
import 'package:cgpa_calculator/core/platform/browser.dart';

// The Worker applies the same two functions (server/src/logs/shape.ts);
// server/test/fixtures/log_shape.json holds both to one answer.

final _pluginCode = RegExp(
  r'^(?:\[|FirebaseException )([\w-]{1,40}/[\w-]{1,60})(?:\]|$)',
);
const _name = r"'[\w$:#.<>?, ]{1,200}'"; // a class or member, in quotes
final _known = RegExp(
  '^(?:((?:TypeError|NoSuchMethodError|LateInitializationError|FormatException): ).*?)?('
  'type $_name is not a subtype of type $_name|method not found: $_name|'
  '(?:Field|Local) $_name has (?:not|already) been initialized|'
  'Null check operator used on a null value|'
  'Cannot (?:read|set) properties of (?:null|undefined)|'
  '(?:null|undefined) is not an object|is not a function|Failed to fetch|'
  'Load failed|NetworkError|Invalid (?:double|radix|date format)|SyntaxError)'
  '|^Instance of $_name',
);
const _sdk = {
  'Bad state': 'StateError',
  'Invalid argument': 'ArgumentError',
  'Unsupported operation': 'UnsupportedError',
  'Concurrent modification': 'ConcurrentModificationError',
  'Stack Overflow': 'StackOverflowError',
};
final _class = RegExp(r'^(?:minified:\w+|\w*(?:Error|Exception))\b');
final _frame = RegExp(r'[\w.-]{1,60}\.(?:js|mjs|dart):\d{1,7}:\d{1,7}');

/// [raw] as a sentence known to hold no data, else the error's class, else
/// `Unknown`.
String messageShape(String raw) {
  final line = raw.trim().split(RegExp(r'[\r\n]')).first;
  final plugin = _pluginCode.firstMatch(line);
  if (plugin != null) return 'FirebaseException ${plugin[1]}';
  final known = _known.firstMatch(line);
  if (known != null) {
    return known[2] == null ? known[0]! : '${known[1] ?? ''}${known[2]}';
  }
  for (final MapEntry(key: text, value: name) in _sdk.entries) {
    if (line.startsWith(text)) return name;
  }
  final name = _class.stringMatch(line) ?? 'Unknown';
  return name.length > 512 ? name.substring(0, 512) : name;
}

/// The code positions of a stack, `file:line:column` a line. The rest of a
/// stack holds the message and page addresses.
String stackFrames(String raw) =>
    _frame.allMatches(raw).take(40).map((m) => m[0]!).join('\n');

/// The build an error came from, as the Worker names it.
String logChannel([AppEnv env = appEnv]) => switch (env) {
  AppEnv.staging => 'staging',
  AppEnv.emulator => 'local',
  AppEnv.prod => appChannel()?.name ?? 'local',
};

/// Sends each distinct error once, three at most a session.
class ErrorLog {
  /// Without [url] it sends nothing.
  ErrorLog({
    this.url = const String.fromEnvironment('POINTER_LOG_URL'),
    this.build = const String.fromEnvironment(
      'POINTER_BUILD',
      defaultValue: 'dev',
    ),
    this.send = sendBeacon,
  });

  final String url;
  final String build;
  final void Function(String url, String body) send;

  /// The screen now open, as telemetry names it (never the address).
  String? route;

  final _sent = <String>{};

  /// Reports an error with its [text] and [stack] as thrown. Never throws.
  void report(String code, String text, String stack) {
    if (url.isEmpty || _sent.length == 3) return;
    try {
      final message = messageShape(text);
      final frames = stackFrames(stack);
      if (!_sent.add('$code $message ${frames.split('\n').first}')) return;
      send(
        '$url/e',
        jsonEncode({
          'code': code,
          'message': message,
          if (frames.isNotEmpty) 'stack': frames,
          if (route != null) 'route': route,
          'channel': logChannel(),
          'build': build,
        }),
      );
    } on Object {
      // A lost report must never become an error of its own.
    }
  }
}

/// The app's log.
final errorLog = ErrorLog();

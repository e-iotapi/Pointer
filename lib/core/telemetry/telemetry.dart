/// Batched, anonymous client telemetry sent to Worker `POST /t` (0 Firebase
/// reads/writes).
///
/// Strict client-side privacy guardrails mirror `server/src/telemetry.ts`:
/// - allowlisted event types: `screen_view`, `action`, `funnel`, `error`, `perf`
/// - name pattern: `^[a-z0-9._:/-]{1,64}$`
/// - max 30 events / 16 KB JSON per flush, 60 s timer + web `visibilitychange`
/// - `keepalive: true` on `POST /t`
/// - strips PII keys (email, uid, name, grade, mark, score, token, auth,
///   secret, pass), `@` values, and strings longer than 120 characters
/// - only sends coarse context (`batch` year, `prog` code, `app_channel`,
///   `platform`); drops silently when offline or when `POINTER_HEADS_URL` is
///   empty.
/// - one `session_summary` action per page hide (`screens`, `actions`,
///   `duration_bucket`, `returning`), counted in memory.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:cgpa_calculator/core/env/app_env.dart';
import 'package:cgpa_calculator/core/platform/browser.dart'
    show AppChannel, appChannel, isStandalone, onPageHidden;
import 'package:cgpa_calculator/core/platform/online.dart' as net;
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:cgpa_calculator/core/shared_feed/shared_feed.dart';
import 'package:cgpa_calculator/core/usage/screen_score.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Allowlisted telemetry event kinds matching `server/src/telemetry.ts`.
const allowedTelemetryEvents = <String>{
  'screen_view',
  'action',
  'funnel',
  'error',
  'perf',
};

/// Maximum events kept in the in-memory ring buffer and sent per POST.
const maxTelemetryBatch = 30;

/// Maximum serialized JSON payload size (bytes) accepted by `POST /t`.
const maxTelemetryBytes = 16384;

/// Maximum serialized JSON size (bytes) for one event's `props`.
const _maxPropsBytes = 512;

/// Background flush interval.
const telemetryFlushEvery = Duration(seconds: 60);

final _nameRe = RegExp(r'^[a-z0-9._:/-]{1,64}$');
final _propKeyRe = RegExp(r'^[a-zA-Z0-9_.-]{1,40}$');
final _piiKeyRe = RegExp(
  r'email|uid|name|grade|mark|score|token|auth|secret|pass',
  caseSensitive: false,
);
final _batchRe = RegExp(r'^[0-9]{4}$');
final _progRe = RegExp(r'^[A-Za-z0-9]{1,8}$');

/// One scrubbed telemetry event ready for `POST /t`.
typedef TelemetryEvent = ({
  String event,
  String name,
  Map<String, Object?> props,
});

/// Removes PII keys, `@`-containing strings, long strings, and non-primitive
/// values; enforces the 512-byte cap matching `server/src/telemetry.ts`.
Map<String, Object?> scrubTelemetryProps(Map<String, Object?>? raw) {
  if (raw == null || raw.isEmpty) return const {};
  final out = <String, Object?>{};
  for (final e in raw.entries) {
    final k = e.key;
    final v = e.value;
    if (_piiKeyRe.hasMatch(k) || !_propKeyRe.hasMatch(k)) continue;
    final Object? clean;
    if (v is String) {
      if (v.length > 120 || v.contains('@')) continue;
      clean = v;
    } else if ((v is num && v.isFinite) || v is bool || v == null) {
      clean = v;
    } else {
      continue;
    }
    out[k] = clean;
    if (utf8.encode(jsonEncode(out)).length > _maxPropsBytes) {
      out.remove(k);
      break;
    }
  }
  return out;
}

/// Coarse non-PII client metadata attached to each `POST /t` batch.
Map<String, String> defaultTelemetryMeta() {
  final out = <String, String>{};
  final rawBatch = AppSettings.instance.batch;
  final fullYear =
      rawBatch > 0 && rawBatch < 100 ? 2000 + rawBatch : rawBatch;
  final batchStr = '$fullYear';
  if (_batchRe.hasMatch(batchStr)) out['batch'] = batchStr;

  final prog = AppSettings.instance.discipline;
  if (_progRe.hasMatch(prog)) out['prog'] = prog;

  final channel =
      appEnv == AppEnv.staging
          ? 'staging'
          : appChannel() == AppChannel.beta
          ? 'beta'
          : 'stable';
  out['app_channel'] = channel;

  final platform =
      kIsWeb && isStandalone()
          ? 'pwa'
          : switch (defaultTargetPlatform) {
            TargetPlatform.iOS => 'ios',
            TargetPlatform.android => 'android',
            TargetPlatform.macOS ||
            TargetPlatform.windows ||
            TargetPlatform.linux => 'desktop',
            _ => 'web',
          };
  out['platform'] = platform;
  return out;
}

/// In-memory 30-event ring buffer with 60 s timer and page-hide flush.
class Telemetry {
  Telemetry({
    SharedFeed? feed,
    bool Function()? online,
    Map<String, String> Function()? meta,
    this.flushInterval = telemetryFlushEvery,
    void Function(void Function())? registerHidden,
    int Function()? nowMs,
    bool Function()? returning,
  }) : _feed = feed ?? sharedFeed,
       _online = online ?? (() => net.isOnline),
       _meta = meta ?? defaultTelemetryMeta,
       _registerHidden = registerHidden ?? onPageHidden,
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _returning = returning ?? (() => ScreenScore.instance.seen);

  final SharedFeed _feed;
  final bool Function() _online;
  final Map<String, String> Function() _meta;
  final Duration flushInterval;
  final void Function(void Function()) _registerHidden;
  final int Function() _now;
  final bool Function() _returning;

  final _buffer = Queue<TelemetryEvent>();
  Timer? _timer;
  bool _hiddenHooked = false;
  bool _flushing = false;

  // The session the next `session_summary` describes.
  int? _sessionStart;
  bool? _wasReturning;
  int _screens = 0;
  int _actions = 0;

  /// Number of events currently buffered.
  int get bufferedCount => _buffer.length;

  /// Starts periodic 60 s flushing and web `visibilitychange` hook once.
  void start() {
    if (!_hiddenHooked) {
      _hiddenHooked = true;
      _registerHidden(() {
        summarizeSession();
        unawaited(flush());
      });
    }
    _timer ??= Timer.periodic(flushInterval, (_) => unawaited(flush()));
  }

  /// Stops the periodic timer (tests / teardown).
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Clears buffered events without sending (sign-out / tests).
  void clear() => _buffer.clear();

  /// Enqueues an allowlisted, scrubbed event into the 30-event ring buffer.
  /// Silently drops invalid names/types, or when the Worker URL is unset.
  void record(String event, String name, {Map<String, Object?>? props}) {
    if (!_feed.enabled) return;
    if (!allowedTelemetryEvents.contains(event)) return;
    final cleanName = name.toLowerCase();
    if (!_nameRe.hasMatch(cleanName)) return;
    final cleanProps = scrubTelemetryProps(props);
    if (_buffer.length >= maxTelemetryBatch) _buffer.removeFirst();
    _buffer.addLast((event: event, name: cleanName, props: cleanProps));
    _sessionStart ??= _now();
    // Read before the first screen is scored, so a first visit is not returning.
    _wasReturning ??= _returning();
    if (event == 'screen_view') _screens++;
    if (event == 'action') _actions++;
    start();
  }

  /// Records one `session_summary` for the screens and actions since the last
  /// one (nothing when there were none). Runs on page hide.
  void summarizeSession() {
    final start = _sessionStart;
    if (start == null || _screens + _actions == 0) return;
    final mins = (_now() - start) / 60000;
    record(
      'action',
      'session_summary',
      props: {
        'screens': _screens,
        'actions': _actions,
        'duration_bucket':
            mins < 1
                ? 'lt1m'
                : mins < 5
                ? '1_5m'
                : mins < 15
                ? '5_15m'
                : '15m_plus',
        'returning': _wasReturning ?? false,
      },
    );
    _sessionStart = null;
    _screens = 0;
    _actions = 0;
  }

  void screenView(String screen, {Map<String, Object?>? props}) =>
      record('screen_view', screen, props: props);

  void action(String name, {Map<String, Object?>? props}) =>
      record('action', name, props: props);

  void funnel(String step, {Map<String, Object?>? props}) =>
      record('funnel', step, props: props);

  void error(String code, {Map<String, Object?>? props}) =>
      record('error', code, props: props);

  void perf(String metric, {Map<String, Object?>? props}) =>
      record('perf', metric, props: props);

  /// Flushes buffered events via `POST /t` with `keepalive: true`.
  /// Drops silently if disabled, offline, or already flushing.
  Future<void> flush() async {
    if (_flushing || _buffer.isEmpty) return;
    if (!_feed.enabled || !_online()) {
      // Drop silently when offline or disabled so memory stays bounded and
      // offline users never build a retry storm.
      if (!_online() || !_feed.enabled) _buffer.clear();
      return;
    }
    _flushing = true;
    try {
      final batch = <TelemetryEvent>[];
      while (_buffer.isNotEmpty) {
        batch.add(_buffer.removeFirst());
      }
      final meta = _meta();
      final payload = _fitPayload(batch, meta);
      if (payload == null) return;
      await _feed.postJson('/t', payload, keepalive: true);
    } on Object {
      // Best-effort only: telemetry never surfaces errors to the user.
    } finally {
      _flushing = false;
    }
  }

  /// Packs as many events as fit within [maxTelemetryBytes] (<= 30 events).
  static Map<String, Object?>? _fitPayload(
    List<TelemetryEvent> events,
    Map<String, String> meta,
  ) {
    final encodedEvents = <Map<String, Object?>>[
      for (final e in events.take(maxTelemetryBatch))
        {
          'event': e.event,
          'name': e.name,
          if (e.props.isNotEmpty) 'props': e.props,
        },
    ];
    while (encodedEvents.isNotEmpty) {
      final body = <String, Object?>{
        'events': encodedEvents,
        if (meta['app_channel'] case final v?) 'app_channel': v,
        if (meta['platform'] case final v?) 'platform': v,
        if (meta['batch'] case final v?) 'batch': v,
        if (meta['prog'] case final v?) 'prog': v,
      };
      if (utf8.encode(jsonEncode(body)).length <= maxTelemetryBytes) {
        return body;
      }
      encodedEvents.removeLast();
    }
    return null;
  }
}

/// Process-wide [Telemetry] singleton (0 Firestore reads/writes).
final telemetry = Telemetry();

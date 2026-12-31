/// Worker-first read shield client for shared campus docs (`/shared/*`),
/// learning endpoints (`/learn/*`), telemetry (`POST /t`), and owner analytics
/// (`/analytics/summary`).
///
/// Reuses [headsUrl], [workerTimeout], and [skipWorkerUntil] from the heads
/// client, authenticates with the caller's Firebase ID token, sends
/// `If-None-Match` for `304` validation, and fails silently to `null` so
/// callers fall back cleanly without stampeding Firestore.
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/heads/heads.dart' show skipWorkerUntil;
import 'package:cgpa_calculator/core/heads/heads_client.dart'
    show headsUrl, workerTimeout;
import 'package:cgpa_calculator/core/platform/online.dart' as net;
import 'package:cgpa_calculator/core/shared_feed/worker_http.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Timestamp keys returned by Firestore REST as ISO-8601 strings by the Worker.
const _timestampKeys = <String>{
  'addedAt',
  'publishedAt',
  'updatedAt',
  'createdAt',
  'moderatedAt',
  'lastAt',
};

/// A shared doc as the Worker served it, and the version of that copy
/// (`X-Pointer-Marker`; null when the Worker did not say). Save the copy under
/// this version, not the head's: the Worker can be a minute or two behind the
/// head. Compare for equality only: a `schemes` version is a hash.
typedef SharedCopy = ({Map<String, dynamic> data, String? marker});

/// Back-off after a Worker failure so outages never hammer the Worker.
const _transientBackoff = Duration(seconds: 30);
const _authBackoff = Duration(seconds: 60);

/// Recursively converts ISO-8601 timestamp strings in known fields to epoch
/// milliseconds so existing `fromMap` decoders accept Worker JSON unchanged.
Object? normalizeWorkerTimestamps(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final e in value.entries)
        '${e.key}':
            _timestampKeys.contains('${e.key}') && e.value is String
                ? (DateTime.tryParse(e.value as String)?.millisecondsSinceEpoch ??
                    e.value)
                : normalizeWorkerTimestamps(e.value),
    };
  }
  if (value is List) {
    return [for (final item in value) normalizeWorkerTimestamps(item)];
  }
  return value;
}

Future<String?> _defaultToken() async {
  try {
    return await FirebaseAuth.instance.currentUser?.getIdToken();
  } on Object {
    return null;
  }
}

/// Authenticated Worker client with in-memory ETag revalidation and per-path
/// failure back-off.
class SharedFeed {
  SharedFeed({
    this.url = headsUrl,
    WorkerSend? send,
    Future<String?> Function()? token,
    bool Function()? online,
    this.timeout = workerTimeout,
    DateTime Function()? now,
    bool respectSkipWorker = true,
  }) : _send = send ?? workerSend,
       _token = token ?? _defaultToken,
       _online = online ?? (() => net.isOnline),
       _now = now ?? DateTime.now,
       _respectSkipWorker = respectSkipWorker;

  /// Worker base URL; empty disables all Worker calls.
  final String url;

  /// Per-request timeout before returning `null`.
  final Duration timeout;

  final WorkerSend _send;
  final Future<String?> Function() _token;
  final bool Function() _online;
  final DateTime Function() _now;
  final bool _respectSkipWorker;

  final _etags = <String, ({String etag, SharedCopy copy})>{};
  final _backoffUntil = <String, DateTime>{};

  String get _base =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  bool get enabled => url.isNotEmpty;

  /// Whether a GET for [path] should be skipped right now.
  bool _coolingDown(String path) {
    final now = _now();
    if (_respectSkipWorker) {
      final skip = skipWorkerUntil;
      if (skip != null && now.isBefore(skip)) return true;
    }
    final until = _backoffUntil[path];
    return until != null && now.isBefore(until);
  }

  /// Clears saved ETags and failure back-offs (account switch or tests).
  void reset() {
    _etags.clear();
    _backoffUntil.clear();
  }

  /// Authenticated `GET` returning decoded JSON map, cached data on `304`, or
  /// `null` when disabled, offline, cooling down, unauthorised, upstream error
  /// (`502`), timed out, or malformed.
  Future<Map<String, dynamic>?> getJson(
    String path, {
    bool ignoreSkipWorker = false,
    bool useBackoff = true,
  }) async =>
      (await _get(
        path,
        ignoreSkipWorker: ignoreSkipWorker,
        useBackoff: useBackoff,
      ))?.data;

  Future<SharedCopy?> _get(
    String path, {
    bool ignoreSkipWorker = false,
    bool useBackoff = true,
  }) async {
    if (!enabled || !_online()) return null;
    if (useBackoff) {
      if (ignoreSkipWorker) {
        final until = _backoffUntil[path];
        if (until != null && _now().isBefore(until)) return null;
      } else if (_coolingDown(path)) {
        return null;
      }
    }
    String? token;
    try {
      token = await _token();
    } on Object {
      return null;
    }
    if (token == null || token.isEmpty) return null;

    final saved = _etags[path];
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      if (saved != null) 'If-None-Match': saved.etag,
    };
    try {
      final r = await _send(
        method: 'GET',
        url: '$_base$path',
        headers: headers,
      ).timeout(timeout);
      if (r.status == 304 && saved != null) {
        return (data: saved.copy.data, marker: r.marker ?? saved.copy.marker);
      }
      if (r.status == 401 || r.status == 403) {
        if (useBackoff) _backoffUntil[path] = _now().add(_authBackoff);
        return null;
      }
      if (r.status != 200) {
        if (useBackoff) _backoffUntil[path] = _now().add(_transientBackoff);
        return null;
      }
      final decoded = jsonDecode(r.body);
      if (decoded is! Map) {
        if (useBackoff) _backoffUntil[path] = _now().add(_transientBackoff);
        return null;
      }
      final copy = (
        data:
            (normalizeWorkerTimestamps(decoded) as Map).cast<String, dynamic>(),
        marker: r.marker,
      );
      _backoffUntil.remove(path);
      if (r.etag != null && r.etag!.isNotEmpty) {
        _etags[path] = (etag: r.etag!, copy: copy);
      }
      return copy;
    } on Object {
      if (useBackoff) _backoffUntil[path] = _now().add(_transientBackoff);
      return null;
    }
  }

  /// Authenticated `GET /shared/<kind>/<campus>` (with `?term=` for `schemes`).
  Future<SharedCopy?> shared(
    String kind,
    String campus, {
    String? term,
  }) {
    final q = term == null ? '' : '?term=${Uri.encodeQueryComponent(term)}';
    return _get('/shared/$kind/$campus$q');
  }

  /// Authenticated `POST` with JSON body and optional `keepalive: true`.
  /// Returns HTTP status code, or `null` when disabled, offline, unauthed, or
  /// failed. Never throws.
  Future<int?> postJson(
    String path,
    Map<String, Object?> payload, {
    bool keepalive = false,
  }) async {
    if (!enabled || !_online()) return null;
    String? token;
    try {
      token = await _token();
    } on Object {
      return null;
    }
    if (token == null || token.isEmpty) return null;
    try {
      final r = await _send(
        method: 'POST',
        url: '$_base$path',
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
        keepalive: keepalive,
      ).timeout(timeout);
      return r.status;
    } on Object {
      return null;
    }
  }
}

/// Process-wide [SharedFeed] instance using `POINTER_HEADS_URL`.
final sharedFeed = SharedFeed();

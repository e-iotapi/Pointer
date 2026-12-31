/// Self-contained Bearer GET helper for the Worker's
/// `GET /shared/notices/<campus>` endpoint.
library;

import 'dart:convert';

import 'package:cgpa_calculator/core/heads/heads_client.dart';
import 'package:cgpa_calculator/core/notices/notice_http_stub.dart'
    if (dart.library.js_interop) 'package:cgpa_calculator/core/notices/notice_http_web.dart'
    as impl;

/// Signature for the injectable GET transport (for tests).
typedef NoticeHttpGet =
    Future<({int status, String body, String? etag, String? marker})> Function(
      String url, {
      required String token,
      String? etag,
    });

/// How long the Worker gets before falling back to local cache / Firestore.
const noticeWorkerTimeout = Duration(seconds: 3);

/// Calls `GET /shared/notices/<campus>` with `Authorization: Bearer <token>`.
///
/// Returns `(status: 200, data: ..., etag: ..., marker: ...)`, `(status: 304,
/// data: null, etag: ..., marker: ...)` on cache hit, or `(status: <code or 0>,
/// data: null, etag: null, marker: null)` when unconfigured, missing a token,
/// timed out, or on any error. `marker` is the version of the served copy
/// (`X-Pointer-Marker`), or null when the Worker did not say.
Future<
  ({int status, Map<String, dynamic>? data, String? etag, String? marker})
>
workerNotices(
  String campus, {
  required Future<String?> Function() idToken,
  String url = headsUrl,
  String? etag,
  NoticeHttpGet fetch = impl.httpGetWithAuth,
}) async {
  if (url.isEmpty) return (status: 0, data: null, etag: null, marker: null);
  try {
    final token = await idToken().timeout(noticeWorkerTimeout);
    if (token == null || token.isEmpty) {
      return (status: 0, data: null, etag: null, marker: null);
    }
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    final r = await fetch(
      '$base/shared/notices/$campus',
      token: token,
      etag: etag,
    ).timeout(noticeWorkerTimeout);
    if (r.status == 304) {
      return (
        status: 304,
        data: null,
        etag: r.etag ?? etag,
        marker: r.marker,
      );
    }
    if (r.status != 200) {
      return (status: r.status, data: null, etag: null, marker: null);
    }
    final decoded = jsonDecode(r.body);
    if (decoded is! Map) return (status: 0, data: null, etag: null, marker: null);
    return (
      status: 200,
      data: decoded.cast<String, dynamic>(),
      etag: r.etag,
      marker: r.marker,
    );
  } on Object {
    return (status: 0, data: null, etag: null, marker: null);
  }
}

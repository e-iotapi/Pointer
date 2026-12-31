/// Authenticated HTTP transport for the Cloudflare Worker.
library;

import 'package:cgpa_calculator/core/shared_feed/worker_http_stub.dart'
    if (dart.library.js_interop) 'package:cgpa_calculator/core/shared_feed/worker_http_web.dart'
    as impl;

/// Response from a Worker HTTP request.
typedef WorkerResponse =
    ({int status, String body, String? etag, String? marker});

/// Function signature for sending Worker HTTP requests (swappable in tests).
typedef WorkerSend =
    Future<WorkerResponse> Function({
      required String method,
      required String url,
      required Map<String, String> headers,
      String? body,
      bool keepalive,
    });

/// Sends an HTTP request to the Worker (web uses `package:web` `fetch`,
/// supporting `Authorization`, `If-None-Match`, and `keepalive: true`).
Future<WorkerResponse> workerSend({
  required String method,
  required String url,
  required Map<String, String> headers,
  String? body,
  bool keepalive = false,
}) => impl.workerSend(
  method: method,
  url: url,
  headers: headers,
  body: body,
  keepalive: keepalive,
);

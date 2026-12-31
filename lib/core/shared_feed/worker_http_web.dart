import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

Future<({int status, String body, String? etag, String? marker})> workerSend({
  required String method,
  required String url,
  required Map<String, String> headers,
  String? body,
  bool keepalive = false,
}) async {
  final hdrs = JSObject();
  for (final e in headers.entries) {
    hdrs.setProperty(e.key.toJS, e.value.toJS);
  }
  final init =
      web.RequestInit(method: method, headers: hdrs, keepalive: keepalive)
        ..body = body?.toJS;
  final r = await web.window.fetch(url.toJS, init).toDart;
  final text =
      (r.status == 204 || r.status == 304) ? '' : (await r.text().toDart).toDart;
  return (
    status: r.status,
    body: text,
    etag: r.headers.get('etag'),
    marker: r.headers.get('x-pointer-marker'),
  );
}

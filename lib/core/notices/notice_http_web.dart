import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<({int status, String body, String? etag, String? marker})> httpGetWithAuth(
  String url, {
  required String token,
  String? etag,
}) async {
  final headers = web.Headers();
  headers.set('Authorization', 'Bearer $token');
  if (etag != null && etag.isNotEmpty) {
    headers.set('If-None-Match', etag);
  }
  final r = await web.window
      .fetch(url.toJS, web.RequestInit(method: 'GET', headers: headers))
      .toDart;
  final body = r.status == 304 ? '' : (await r.text().toDart).toDart;
  return (
    status: r.status,
    body: body,
    etag: r.headers.get('etag'),
    marker: r.headers.get('x-pointer-marker'),
  );
}

/// Non-web builds have no Worker transport.
Future<({int status, String body, String? etag, String? marker})> workerSend({
  required String method,
  required String url,
  required Map<String, String> headers,
  String? body,
  bool keepalive = false,
}) => throw UnsupportedError('workerSend needs the web build');

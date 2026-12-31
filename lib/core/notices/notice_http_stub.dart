/// Non-web builds have no Worker to ask.
Future<({int status, String body, String? etag, String? marker})>
httpGetWithAuth(String url, {required String token, String? etag}) =>
    throw UnsupportedError('httpGetWithAuth needs the web build');

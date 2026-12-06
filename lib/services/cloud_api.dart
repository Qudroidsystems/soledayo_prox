import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// An error from the church server, with a message that can be shown as it is.
class CloudError implements Exception {
  const CloudError(this.status, this.code, this.message);

  final int status; // 0 = could not reach the server
  final String code;
  final String message;

  bool get signedOut => status == 401;
  bool get offline => status == 0;

  @override
  String toString() => message;
}

/// Talks to the SOLEDAYO ProX server (the Laravel app on the church's hosting): JSON over HTTPS.
class CloudApi {
  CloudApi(String serverUrl, {this.token}) : base = apiBase(serverUrl);

  /// ".../api/prox" for what the operator typed: "prox.church.org", "https://prox.church.org/", ".../api".
  static String apiBase(String typed) {
    var u = typed.trim();
    if (u.isEmpty) return '';
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    u = u.replaceAll(RegExp(r'/+$'), '');
    if (u.endsWith('/api/prox')) return u;
    if (u.endsWith('/api')) return '$u/prox';
    return '$u/api/prox';
  }

  final String base;
  String? token;

  static final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 20);

  Future<Map<String, dynamic>> get(String path) => _send('GET', path);
  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) => _send('POST', path, body ?? const {});
  Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body) => _send('PATCH', path, body);
  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    if (base.isEmpty) throw const CloudError(0, 'no_server', 'No church server is set up.');
    try {
      final req = await _http.openUrl(method, Uri.parse('$base$path')).timeout(const Duration(seconds: 12));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      Map<String, dynamic> data;
      try {
        final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
        data = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{'data': decoded};
      } catch (_) {
        throw CloudError(res.statusCode, 'not_prox',
            'That address answered, but it is not the SOLEDAYO ProX server (check the address and that the server folder was uploaded).');
      }
      if (res.statusCode >= 400) {
        throw CloudError(res.statusCode, data['error']?.toString() ?? 'error', data['message']?.toString() ?? 'The server said no (${res.statusCode}).');
      }
      return data;
    } on CloudError {
      rethrow;
    } on TimeoutException {
      throw const CloudError(0, 'timeout', 'The server did not answer in time. Check the internet connection.');
    } on SocketException {
      throw const CloudError(0, 'offline', 'Could not reach the church server. Check the internet connection and the address.');
    } on HandshakeException {
      throw const CloudError(0, 'ssl', 'The server\'s security certificate was refused. Use https:// with a valid certificate.');
    } on FormatException {
      throw const CloudError(0, 'bad_address', 'That server address does not look right.');
    }
  }
}

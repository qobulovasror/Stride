import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.detail]);
  final int status;
  final String code;
  final String message;
  final dynamic detail;

  bool get isStale => code == 'stale_plan_version';
  bool get isOffline => status == 0;
  bool get isAuth => status == 401 || status == 403;
  bool get isAiUnavailable => code == 'ai_unavailable';

  @override
  String toString() => message;
}

/// Tarmoq mijozi. Xatolarni foydalanuvchi ko'radigan turlarga ajratadi:
/// offline, autentifikatsiya, eskirgan versiya, AI ishlamayapti.
class ApiClient {
  ApiClient({required this.baseUrl, this.token, http.Client? inner})
      : _http = inner ?? http.Client();

  String baseUrl;
  String? token;
  final http.Client _http;
  final Duration timeout = const Duration(seconds: 20);

  Map<String, String> get _headers => {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      };

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, String>? query}) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    http.Response res;
    try {
      final req = http.Request(method, uri)..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      final streamed = await _http.send(req).timeout(timeout);
      res = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw ApiException(0, 'offline', 'Server javob bermadi');
    } catch (e) {
      throw ApiException(0, 'offline', 'Internet aloqasi yo‘q');
    }
    final decoded = res.body.isEmpty ? null : jsonDecode(res.body);
    if (res.statusCode >= 400) {
      final m = decoded is Map ? decoded : const {};
      throw ApiException(
        res.statusCode,
        m['error'] as String? ?? 'http_${res.statusCode}',
        m['message'] as String? ?? 'So‘rov bajarilmadi (${res.statusCode})',
        m['detail'],
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query}) async =>
      Map<String, dynamic>.from(await _send('GET', path, query: query) as Map);

  Future<Map<String, dynamic>> post(String path, [Object? body]) async {
    final r = await _send('POST', path, body: body ?? const {});
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> patch(String path, Object body) async =>
      Map<String, dynamic>.from(await _send('PATCH', path, body: body) as Map);

  Future<Map<String, dynamic>> put(String path, Object body) async =>
      Map<String, dynamic>.from(await _send('PUT', path, body: body) as Map);

  Future<void> delete(String path, [Object? body]) => _send('DELETE', path, body: body);

  void close() => _http.close();
}

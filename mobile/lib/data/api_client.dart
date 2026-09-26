import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// MASVS-NETWORK-1: token faqat shifrlangan kanal orqali ketadi.
/// Debug build'da emulator va lokal tarmoq (LAN) uchun `http` ham ruxsat etiladi.
bool isAllowedBaseUrl(String url, {bool allowLocalHttp = kDebugMode}) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return false;
  if (u.scheme == 'https') return true;
  if (u.scheme != 'http' || !allowLocalHttp) return false;
  if (u.host == 'localhost') return true;
  // Faqat haqiqiy IP: `10.evil.com` kabi nom LAN deb qabul qilinmaydi.
  final ip = InternetAddress.tryParse(u.host);
  if (ip == null || ip.type != InternetAddressType.IPv4) return false;
  final b = ip.rawAddress;
  return b[0] == 127 || b[0] == 10 || (b[0] == 192 && b[1] == 168) || (b[0] == 172 && b[1] >= 16 && b[1] <= 31);
}

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.detail]);
  final int status;
  final String code;
  final String message;
  final dynamic detail;

  bool get isStale => code == 'stale_plan_version';
  bool get isOffline => status == 0;
  bool get isInsecureUrl => code == 'insecure_url';
  /// Sessiya yo'q yoki tugagan — qayta kirish kerak. 403 esa "huquq yetmaydi".
  bool get isAuth => status == 401;
  bool get isAiUnavailable => code == 'ai_unavailable';

  @override
  String toString() => message;
}

/// Tarmoq mijozi. Xatolarni foydalanuvchi ko'radigan turlarga ajratadi:
/// offline, autentifikatsiya, eskirgan versiya, AI ishlamayapti.
class ApiClient {
  ApiClient({required this.baseUrl, this.token, this.onUnauthorized, http.Client? inner})
      : _http = inner ?? http.Client();

  String baseUrl;
  String? token;

  /// Server tokenni tanimasa (401) chaqiriladi: ilova foydalanuvchini qayta kirishga yuboradi.
  /// Bitta mijozda bir marta — parallel so'rovlar bir necha marta chiqarib yubormaydi.
  final void Function()? onUnauthorized;
  bool _unauthorizedFired = false;
  final http.Client _http;
  final Duration timeout = const Duration(seconds: 20);

  Map<String, String> get _headers => {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      };

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, String>? query}) async {
    if (!isAllowedBaseUrl(baseUrl)) {
      throw ApiException(-1, 'insecure_url', 'Server manzili https bo‘lishi kerak: $baseUrl');
    }
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    http.Response res;
    try {
      final req = http.Request(method, uri)..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      // Butun javob (sarlavha + tana) bitta muddatda: osilgan tana flush navbatini to'xtatmasin.
      res = await _http.send(req).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      throw ApiException(0, 'offline', 'Server javob bermadi');
    } catch (e) {
      throw ApiException(0, 'offline', 'Internet aloqasi yo‘q');
    }
    final decoded = res.body.isEmpty ? null : jsonDecode(res.body);
    if (res.statusCode == 401 && token != null && !_unauthorizedFired) {
      _unauthorizedFired = true;
      onUnauthorized?.call();
    }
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

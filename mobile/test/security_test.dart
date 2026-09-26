import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stride/data/api_client.dart';
import 'package:stride/state/token_store.dart';

void main() {
  group('isAllowedBaseUrl (MASVS-NETWORK-1)', () {
    test('https doim ruxsat', () {
      expect(isAllowedBaseUrl('https://stride.example.uz', allowLocalHttp: false), isTrue);
    });
    test('release: http umuman yo‘q', () {
      expect(isAllowedBaseUrl('http://10.0.2.2:8787', allowLocalHttp: false), isFalse);
      expect(isAllowedBaseUrl('http://192.168.1.10:8787', allowLocalHttp: false), isFalse);
    });
    test('debug: faqat lokal/LAN http', () {
      expect(isAllowedBaseUrl('http://10.0.2.2:8787', allowLocalHttp: true), isTrue);
      expect(isAllowedBaseUrl('http://192.168.1.10:8787', allowLocalHttp: true), isTrue);
      expect(isAllowedBaseUrl('http://172.20.0.5', allowLocalHttp: true), isTrue);
      expect(isAllowedBaseUrl('http://stride.example.uz', allowLocalHttp: true), isFalse);
      expect(isAllowedBaseUrl('ftp://10.0.2.2', allowLocalHttp: true), isFalse);
      expect(isAllowedBaseUrl('not a url', allowLocalHttp: true), isFalse);
      expect(isAllowedBaseUrl('http://10.evil.com', allowLocalHttp: true), isFalse);
    });
  });

  group('ApiClient 401', () {
    test('token bilan 401 kelsa onUnauthorized chaqiriladi, 403 da yo‘q', () async {
      var calls = 0;
      final inner = MockClient((req) async => http.Response(
            '{"error":"x","message":"m"}', req.url.path == '/a' ? 401 : 403,
            headers: {'content-type': 'application/json'}));
      final c = ApiClient(baseUrl: 'https://s.example', token: 't', onUnauthorized: () => calls++, inner: inner);
      await expectLater(c.getJson('/a'), throwsA(isA<ApiException>().having((e) => e.isAuth, 'isAuth', isTrue)));
      await expectLater(c.getJson('/b'), throwsA(isA<ApiException>().having((e) => e.isAuth, 'isAuth', isFalse)));
      expect(calls, 1);
      // Parallel 401 lar sessiyani bir marta tugatadi.
      await expectLater(c.getJson('/a'), throwsA(isA<ApiException>()));
      expect(calls, 1);
    });

    test('xavfsiz bo‘lmagan manzil "offline" deb ko‘rsatilmaydi', () async {
      final c = ApiClient(baseUrl: 'http://stride.example', token: 't', inner: MockClient((_) async => http.Response('{}', 200)));
      await expectLater(c.getJson('/x'), throwsA(isA<ApiException>()
          .having((e) => e.isOffline, 'isOffline', isFalse)
          .having((e) => e.isInsecureUrl, 'isInsecureUrl', isTrue)));
    });

    test('tokensiz (kirish) 401 sessiyani tugatmaydi', () async {
      var calls = 0;
      final inner = MockClient((_) async => http.Response('{}', 401));
      final c = ApiClient(baseUrl: 'https://s.example', onUnauthorized: () => calls++, inner: inner);
      await expectLater(c.post('/v1/auth/login', {}), throwsA(isA<ApiException>()));
      expect(calls, 0);
    });
  });

  test('MemoryTokenStore', () async {
    final s = MemoryTokenStore();
    expect(await s.read(), isNull);
    await s.write('abc');
    expect(await s.read(), 'abc');
    await s.delete();
    expect(await s.read(), isNull);
  });
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stride/data/api_client.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/onboarding/forgot_password_screen.dart';

void main() {
  testWidgets('parolni tiklash: kod so‘rash → kod va yangi parol', (tester) async {
    final calls = <String, Map>{};
    final api = ApiClient(baseUrl: 'https://s.example', inner: MockClient((req) async {
      calls[req.url.path] = jsonDecode(req.body) as Map;
      return req.url.path.endsWith('forgot')
          ? http.Response(jsonEncode({'ok': true, 'message': 'Kod yuborildi.'}), 202)
          : http.Response(jsonEncode({'ok': true}), 200);
    }));
    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        builder: (c, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
        home: Builder(builder: (c) => Scaffold(body: TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const ForgotPasswordScreen(email: 'a@b.uz'))),
          child: const Text('open'),
        ))),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kod yuborish'));
    await tester.pumpAndSettle();
    expect(calls['/v1/auth/password/forgot'], {'email': 'a@b.uz'});
    expect(find.text('Kod yuborildi.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Kod'), 'ABCD2345');
    await tester.enterText(find.widgetWithText(TextField, 'Yangi parol (kamida 8 belgi)'), 'yangi-parol-1');
    await tester.tap(find.text('Parolni yangilash'));
    await tester.pumpAndSettle();
    expect(calls['/v1/auth/password/reset'], {'email': 'a@b.uz', 'code': 'ABCD2345', 'newPassword': 'yangi-parol-1'});
    expect(find.text('open'), findsOneWidget); // ekran yopildi
  });
}

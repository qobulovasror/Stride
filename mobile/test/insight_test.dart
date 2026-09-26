import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/results/results_screen.dart';
import 'package:stride/ui/results/weekly_review_screen.dart';

class _Repo implements Repository {
  String? asked;
  @override
  Future<Map<String, dynamic>> weeklyReview(String planId) async => {
        'from': '2026-09-14', 'to': '2026-09-20', 'aiAvailable': true, 'narrative': 'Yaxshi hafta.',
        'stats': {'total': 5, 'counts': {'done': 4, 'partial': 0, 'no_record': 1}},
      };
  @override
  Future<Map<String, dynamic>> chat(String message, {String? planId}) async {
    asked = message;
    return {'reply': 'O‘zgartirish kerak emas.', 'proposal': null};
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('o‘lchov xulosasi: birinchi → oxirgi va farq', () {
    final m = {'unit': 'kg', 'points': [{'value': 72}, {'value': 71.2}, {'value': 70.5}]};
    expect(measurementSummary(m), '3 ta qayd · birinchi 72 → oxirgi 70.5 kg (−1.5)');
  });

  test('namuna reja ilovaga qo‘shilgan va versiyalangan', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final doc = jsonDecode(await rootBundle.loadString('assets/samples/namuna-reja.json')) as Map;
    expect(doc['strideImportVersion'], 1);
    expect((doc['actions'] as List), isNotEmpty);
    // Ilova ichidagi nusxa repodagi namuna bilan bir xil bo'lishi shart (ajralib ketmasin).
    expect(await rootBundle.loadString('assets/samples/namuna-reja.json'), File('../samples/namuna-reja.json').readAsStringSync());
  });

  testWidgets('haftalik sharhdan keyin AI dan moslash so‘raladi; taklif yo‘q bo‘lsa javob ko‘rsatiladi', (tester) async {
    final repo = _Repo();
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        builder: (c, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
        home: const WeeklyReviewScreen(planId: 'p1'),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('AI dan so‘rash'));
    await tester.pumpAndSettle();
    expect(repo.asked, contains('moslash'));
    expect(find.text('O‘zgartirish kerak emas.'), findsOneWidget);
  });
}

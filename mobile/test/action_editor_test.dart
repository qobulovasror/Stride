import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/plan/action_editor_screen.dart';

class _Repo implements Repository {
  List<Map<String, dynamic>>? ops;
  String? scope;
  @override
  Future<Map<String, dynamic>> editPlan(String planId, List<Map<String, dynamic>> ops, String reason,
      {String scope = 'future_occurrences'}) async {
    this.ops = ops;
    this.scope = scope;
    return {};
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _existing = {
  'stableKey': 'kuch', 'title': 'Kuch', 'domain': 'exercise', 'durationMin': 20,
  'howSteps': [{'text': 'Isinish'}],
  'plannedQuantity': {'exercises': [{'name': 'Press', 'sets': 3, 'reps': 8, 'weightKg': 10, 'restSec': 90}]},
  'scheduleRule': {'kind': 'daily', 'time': '07:00'},
};

Future<_Repo> _open(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(700, 2600);
  addTearDown(tester.view.reset);
  final repo = _Repo();
  await tester.pumpWidget(ProviderScope(
    overrides: [repositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(
      theme: buildTheme(StridePalette.green, Brightness.light),
      builder: (c, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
      home: Builder(builder: (c) => Scaffold(body: TextButton(
        onPressed: () => Navigator.of(c).push(MaterialPageRoute(
          builder: (_) => const ActionEditorScreen(planId: 'p', snapshot: {}, existing: _existing),
        )),
        child: const Text('open'),
      ))),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('qadam va mashq miqdori tahrirlanadi (bundan keyin)', (tester) async {
    final repo = await _open(tester);
    expect(find.widgetWithText(TextField, '1-qadam'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Takror'), '10');
    await tester.tap(find.text('Qadam qo‘shish'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, '2-qadam'), 'Cho‘zilish');
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(repo.scope, 'future_occurrences');
    final fields = repo.ops!.single['fields'] as Map;
    expect(fields['howSteps'], [{'text': 'Isinish'}, {'text': 'Cho‘zilish'}]);
    // Ko'rinmaydigan `restSec` saqlanadi.
    expect((fields['plannedQuantity'] as Map)['exercises'], [{'name': 'Press', 'sets': 3, 'reps': 10, 'weightKg': 10, 'restSec': 90}]);
  });

  testWidgets('"Faqat bugun" faqat ruxsat etilgan maydonlarni yuboradi', (tester) async {
    final repo = await _open(tester);
    await tester.tap(find.text('Faqat bugun'));
    await tester.pump();
    // O'zgarishsiz saqlash — so'rov yuborilmaydi.
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(repo.ops, isNull);
    expect(find.textContaining('o‘zgarish yo‘q'), findsOneWidget);
    // Nom maydoni bu rejimda o'chirilgan.
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Nomi')).enabled, isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Davomiylik (daq)'), '10');
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(repo.scope, 'today');
    expect(repo.ops!.single['fields'], {'durationMin': 10});
  });

  testWidgets('chegaradan tashqari yondashuv soni saqlanmaydi', (tester) async {
    final repo = await _open(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Yondashuv'), '25');
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(repo.ops, isNull);
    expect(find.textContaining('yondashuv 1–20'), findsOneWidget);
  });
}

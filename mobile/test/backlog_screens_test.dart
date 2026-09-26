import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/settings/goals_screen.dart';
import 'package:stride/ui/settings/sources_screen.dart';
import 'package:stride/ui/today/correct_record_sheet.dart';

class _Repo implements Repository {
  final calls = <String, Object?>{};
  @override
  Future<List<Map<String, dynamic>>> plansRaw() async => [
        {'id': 'p1', 'title': 'Reja', 'goal_id': 'g1', 'goal_title': 'Kuch', 'goal_status': 'developing', 'priority': 2},
      ];
  @override
  Future<Map<String, dynamic>> weekLoad() async => {
        'capacityMin': 40,
        'days': [for (var d = 1; d <= 7; d++) {'weekday': d, 'totalMin': d == 1 ? 50 : 30, 'over': d == 1, 'items': []}],
      };
  @override
  Future<void> patchGoal(String id, Map<String, dynamic> body) async => calls['patchGoal'] = body;
  @override
  Future<List<Map<String, dynamic>>> sources() async => [
        {'id': 's1', 'title': 'WHO', 'status': 'active', 'claim_count': 2},
      ];
  @override
  Future<void> patchSource(String id, Map<String, dynamic> body) async => calls['patchSource'] = body;
  @override
  Future<List<Map<String, dynamic>>> sourceAffected(String id) async => [
        {'title': 'Tez yurish', 'plan_title': 'Reja'},
      ];
  @override
  Future<void> correctRecord(String occurrenceId, Map<String, dynamic> body) async => calls['correct'] = body;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _app(Widget home, _Repo repo) => ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        builder: (c, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
        home: Scaffold(body: home),
      ),
    );

void main() {
  testWidgets('maqsadlar: oshib ketgan kun va ustuvorlikni o‘zgartirish', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(700, 2000);
    addTearDown(tester.view.reset);
    final repo = _Repo();
    await tester.pumpWidget(_app(const GoalsScreen(), repo));
    await tester.pumpAndSettle();
    expect(find.textContaining('50 daq / 40 — oshib ketdi'), findsOneWidget);
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 (eng muhim)').last);
    await tester.pumpAndSettle();
    expect(repo.calls['patchGoal'], {'priority': 1});
  });

  testWidgets('manba eskirgan deb belgilansa ta’sirlangan amallar ko‘rsatiladi', (tester) async {
    final repo = _Repo();
    await tester.pumpWidget(_app(const SourcesScreen(), repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eskirgan'));
    await tester.pumpAndSettle();
    expect((repo.calls['patchSource'] as Map)['status'], 'outdated');
    expect(find.textContaining('Tez yurish (Reja)'), findsOneWidget);
  });

  testWidgets('qaydni tuzatish sababsiz saqlanmaydi', (tester) async {
    final repo = _Repo();
    final o = ActionOccurrence(id: 'o1', planId: 'p', actionStableKey: 'a', scheduledDate: '2026-09-20',
        status: 'done', title: 'Tez yurish', events: const [{'status': 'done'}]);
    await tester.pumpWidget(_app(CorrectRecordSheet(occurrence: o), repo));
    await tester.tap(find.text('Tuzatishni saqlash'));
    await tester.pump();
    expect(repo.calls['correct'], isNull);
    expect(find.textContaining('sababini yozing'), findsOneWidget);
    await tester.tap(find.text('Qisman bajarildi'));
    await tester.enterText(find.widgetWithText(TextField, 'Nega tuzatilmoqda?'), 'noto‘g‘ri bosganman');
    await tester.tap(find.text('Tuzatishni saqlash'));
    await tester.pumpAndSettle();
    expect(repo.calls['correct'], {'status': 'partial', 'reason': 'noto‘g‘ri bosganman'});
  });
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stride/data/local_db.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/state/reminder_service.dart';
import 'package:stride/state/settings.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/today/session_screen.dart';

class _Repo implements Repository {
  final recorded = <Map<String, Object?>>[];
  final gate = Completer<void>();
  @override
  Future<void> recordCompletion({required String occurrenceId, required String status,
      Map<String, dynamic>? actualPayload, int? difficulty, String? note}) async {
    recorded.add({'status': status, 'payload': actualPayload, 'difficulty': difficulty});
    await gate.future;
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

final _occ = ActionOccurrence(
  id: 'occ-s', planId: 'p', actionStableKey: 'kuch', scheduledDate: '2026-09-27', status: 'planned',
  title: 'Kuch mashqi', domain: 'exercise', scheduledTime: '07:00',
  plannedQuantity: const {'exercises': [{'name': 'Press', 'sets': 2, 'reps': 8}]},
);

/// Haqiqiy SQLite I/O tugashini shart bajarilguncha kutadi (qat'iy kechikish CI da beqaror).
Future<void> _until(WidgetTester tester, bool Function() done, {Duration timeout = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('kutilgan holat $timeout ichida bo‘lmadi');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

Future<(_Repo, LocalDb)> _pump(WidgetTester tester) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  SharedPreferences.setMockInitialValues({});
  final (db, prefs) = (await tester.runAsync(() async =>
      (await LocalDb.open(path: inMemoryDatabasePath), await SharedPreferences.getInstance())))!;
  addTearDown(() => tester.runAsync(db.close));
  final repo = _Repo();
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(600, 2400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      localDbProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      reminderSyncProvider.overrideWithValue(() async => 0),
    ],
    child: MaterialApp(
      theme: buildTheme(StridePalette.green, Brightness.light),
      builder: (c, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
      home: SessionScreen(occurrence: _occ),
    ),
  ));
  // Qoralama SQLite dan tiklanadi (haqiqiy async I/O).
  await _until(tester, () => find.text('Yakunlash').evaluate().isNotEmpty);
  return (repo, db);
}

void main() {
  testWidgets('qiyinlik ma’nosi ko‘rinadi va qoralamaga yoziladi', (tester) async {
    final (_, db) = await _pump(tester);
    expect(find.text('1 — juda oson · 5 — juda qiyin'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('4 — Qiyin'));
    await tester.pump();
    expect(find.text('4 — Qiyin'), findsOneWidget);
    SessionDraft? draft;
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (draft?.difficulty != 4 && DateTime.now().isBefore(end)) {
      draft = await tester.runAsync<SessionDraft?>(() => db.draft('occ-s'));
      await tester.pump();
    }
    expect(draft?.difficulty, 4);
  });

  testWidgets('"Yakunlash" ni ikki marta bosish bitta qayd yozadi', (tester) async {
    final (repo, _) = await _pump(tester);
    await tester.tap(find.text('Yakunlash'));
    await tester.pump();
    await tester.tap(find.text('Yakunlash'), warnIfMissed: false);
    await tester.pump();
    // Qayd oldidan lokal SQLite o'qiladi — haqiqiy I/O tugashini kutamiz.
    await _until(tester, () => repo.recorded.isNotEmpty);
    expect(repo.recorded, hasLength(1));
    expect(repo.recorded.single['status'], 'done');
    repo.gate.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  });

  testWidgets('o‘tkazishda sabab so‘raladi va natijaga yoziladi', (tester) async {
    final (repo, _) = await _pump(tester);
    await tester.tap(find.text('O‘tkazildi'));
    await tester.pumpAndSettle();
    expect(find.text('Nima xalaqit berdi? (ixtiyoriy)'), findsOneWidget);
    await tester.tap(find.text('Vaqt yetmadi'));
    await _until(tester, () => repo.recorded.isNotEmpty);
    expect(repo.recorded.single['status'], 'skipped');
    expect((repo.recorded.single['payload'] as Map)['skipReason'], 'time');
    repo.gate.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  });
}

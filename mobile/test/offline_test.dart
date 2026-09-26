import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stride/data/api_client.dart';
import 'package:stride/data/local_db.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';

Map<String, dynamic> _completion(String id) => {
      'clientEventId': id, 'occurrenceId': 'occ', 'status': 'done', 'recordedAt': '2026-09-21T06:00:00.000Z',
    };

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late LocalDb db;
  setUp(() async => db = await LocalDb.open(path: inMemoryDatabasePath));
  tearDown(() async => db.close());

  Repository repoWith(MockClient c) => Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: c), db: db);

  test('parallel flush bitta yozuvni ikki marta yubormaydi', () async {
    var calls = 0;
    final gate = Completer<void>();
    final repo = repoWith(MockClient((req) async {
      calls++;
      await gate.future;
      final ids = ((jsonDecode(req.body) as Map)['completions'] as List).map((e) => (e as Map)['clientEventId']).toList();
      return http.Response(jsonEncode({'applied': ids}), 200);
    }));
    await db.enqueue('completion', _completion('evt-par-0001'));
    final a = repo.flush();
    final b = repo.flush();
    gate.complete();
    await Future.wait([a, b]);
    expect(calls, 1, reason: 'ikkinchi flush birinchisi tugagach bo‘sh navbatni ko‘radi');
    expect(await db.outboxCount(), 0);
  });

  test('xatodan keyin backoff: fondagi yuborish kutadi, qo‘lda yangilash yuboradi', () async {
    var fail = true;
    var calls = 0;
    final repo = repoWith(MockClient((req) async {
      calls++;
      if (fail) return http.Response('', 503);
      final ids = ((jsonDecode(req.body) as Map)['completions'] as List).map((e) => (e as Map)['clientEventId']).toList();
      return http.Response(jsonEncode({'applied': ids}), 200);
    }));
    await db.enqueue('completion', _completion('evt-bo-00001'));
    await repo.flush(onlyDue: true);
    expect(calls, 1);
    fail = false;
    await repo.flush(onlyDue: true);
    expect(calls, 1, reason: 'backoff muddati kelmagan');
    expect(await db.pendingOutbox(onlyDue: true, now: DateTime.now().add(const Duration(seconds: 6))), hasLength(1));
    await repo.flush();
    expect(calls, 2);
    expect(await db.outboxCount(), 0);
  });

  test('backoff eksponensial va 30 daqiqa bilan chegaralangan', () {
    expect(LocalDb.backoff(0), const Duration(seconds: 5));
    expect(LocalDb.backoff(3), const Duration(seconds: 40));
    expect(LocalDb.backoff(20), const Duration(minutes: 30));
  });

  test('server tasdiqlamagan yozuv navbatdan o‘chmaydi', () async {
    final repo = repoWith(MockClient((_) async => http.Response(jsonEncode({'ok': true}), 200)));
    await db.enqueue('completion', _completion('evt-keep-0001'));
    final st = await repo.flush();
    expect(st.pending, 1);
    final repo2 = repoWith(MockClient((_) async => http.Response(jsonEncode({'applied': [], 'duplicates': []}), 200)));
    await repo2.flush();
    expect(await db.outboxCount(), 1);
  });

  test('recordCompletion tarmoqni kutmaydi (offline-first)', () async {
    final gate = Completer<http.Response>();
    final repo = repoWith(MockClient((_) => gate.future));
    await repo.recordCompletion(occurrenceId: 'occ-x', status: 'done')
        .timeout(const Duration(seconds: 1));
    expect(await db.outboxCount(), 1);
    gate.complete(http.Response(jsonEncode({'applied': []}), 200));
    await repo.flush();
  });

  test('qoralama qiyinlik, izoh va uyqu bo‘laklarini saqlaydi', () async {
    final d = SessionDraft(occurrenceId: 'occ-s', startedAt: DateTime(2026, 9, 21, 22))
        .copyWith(difficulty: 4, note: 'charchadim', sleepSegments: [
      {'start': '2026-09-20T23:00:00.000', 'end': '2026-09-21T05:00:00.000', 'kind': 'main'},
    ]);
    await db.saveDraft(d);
    final back = (await db.draft('occ-s'))!;
    expect(back.difficulty, 4);
    expect(back.note, 'charchadim');
    expect(back.sleepSegments.single['kind'], 'main');
    expect(back.copyWith(clearDifficulty: true).difficulty, isNull);
  });
}

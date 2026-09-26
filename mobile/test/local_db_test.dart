import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stride/data/api_client.dart';
import 'package:stride/data/local_db.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';

ActionOccurrence _occ(String id, {String status = 'planned'}) => ActionOccurrence(
      id: id, planId: 'plan-1', actionStableKey: 'mashq', scheduledDate: '2026-09-21',
      scheduledTime: '07:00', durationMin: 20, status: status, title: 'Ertalabki kuch mashqi',
      domain: 'exercise',
      plannedQuantity: const {
        'exercises': [
          {'name': 'Yelka pressi', 'sets': 3, 'reps': 8, 'weightKg': 8}
        ]
      },
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalDb db;

  setUp(() async {
    db = await LocalDb.open(path: inMemoryDatabasePath);
  });
  tearDown(() async => db.close());

  test('sessiya qoralamasi saqlanadi va ilova qayta ochilganda tiklanadi', () async {
    // Restart sinovi uchun haqiqiy fayl kerak (xotiradagi baza qayta ochilmaydi).
    final tmp = Directory.systemTemp.createTempSync('stride_test');
    final path = p.join(tmp.path, 'restart.db');
    await db.close();
    db = await LocalDb.open(path: path);
    final draft = SessionDraft(
      occurrenceId: 'occ-1', startedAt: DateTime(2026, 9, 21, 7, 2),
      currentStep: 1,
      sets: [
        {'exerciseIndex': 0, 'name': 'Yelka pressi', 'reps': 8, 'weightKg': 8.0},
        {'exerciseIndex': 0, 'name': 'Yelka pressi', 'reps': 7, 'weightKg': 8.0},
      ],
      note: 'Ikkinchi yondashuv og‘ir keldi',
      difficulty: 4,
    );
    await db.saveDraft(draft);

    // "Ilovani yopib ochish": bazani yopib, xuddi shu faylni qayta ochamiz.
    await db.close();
    db = await LocalDb.open(path: path);

    final restored = await db.draft('occ-1');
    expect(restored, isNotNull);
    expect(restored!.sets, hasLength(2));
    expect(restored.sets[1]['reps'], 7);
    expect(restored.difficulty, 4);
    expect(restored.note, contains('og‘ir'));
  });

  test('yakunlangan sessiyaning qoralamasi o‘chiriladi', () async {
    await db.saveDraft(SessionDraft(occurrenceId: 'occ-2', startedAt: DateTime.now()));
    expect(await db.draft('occ-2'), isNotNull);
    await db.dropDraft('occ-2');
    expect(await db.draft('occ-2'), isNull);
  });

  test('reja keshi offline o‘qish uchun saqlanadi', () async {
    await db.cacheOccurrences([_occ('occ-1'), _occ('occ-2')], forDate: '2026-09-21');
    final list = await db.occurrencesFor('2026-09-21');
    expect(list, hasLength(2));
    expect(list.first.plannedQuantity!['exercises'], isA<List>());
    // Qayta yozish dublikat yaratmaydi.
    await db.cacheOccurrences([_occ('occ-1')], forDate: '2026-09-21');
    expect(await db.occurrencesFor('2026-09-21'), hasLength(1));
  });

  test('offline qayd navbatga tushadi va yuborilgach tozalanadi', () async {
    final sent = <Map<String, dynamic>>[];
    var fail = true;
    final client = MockClient((req) async {
      if (fail) return http.Response('', 500);
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      sent.add(body);
      final ids = (body['completions'] as List).map((c) => (c as Map)['clientEventId']).toList();
      return http.Response(jsonEncode({'applied': ids, 'duplicates': [], 'conflicts': []}), 200);
    });
    final repo = Repository(
      api: ApiClient(baseUrl: 'https://test', token: 't', inner: client),
      db: db,
    );
    await db.cacheOccurrences([_occ('occ-1')], forDate: '2026-09-21');

    await repo.recordCompletion(occurrenceId: 'occ-1', status: 'done', difficulty: 3);
    expect(await db.outboxCount(), 1, reason: 'server xato berdi — navbat saqlanadi');
    final local = (await db.occurrencesFor('2026-09-21')).first;
    expect(local.status, 'done', reason: 'lokal holat darhol yangilanadi');

    fail = false;
    final status = await repo.flush();
    expect(status.pending, 0);
    expect(sent.single['completions'], hasLength(1));
    // Har qayd o'zining barqaror client identifikatoriga ega.
    expect((sent.single['completions'] as List).first['clientEventId'], startsWith('evt-'));
  });

  test('navbat bir necha turdagi yozuvni birga yuboradi', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      bodies.add(body);
      final ids = [
        for (final k in ['completions', 'measurements', 'sleepSegments'])
          for (final e in body[k] as List) (e as Map)['clientEventId'],
      ];
      return http.Response(jsonEncode({'applied': ids, 'duplicates': [], 'conflicts': []}), 200);
    });
    final repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: client), db: db);
    await db.enqueue('measurement', {'clientEventId': 'evt-m-1', 'metric': 'weight_kg', 'value': 72.0, 'unit': 'kg', 'recordedAt': '2026-09-21T06:00:00.000Z'});
    await db.enqueue('sleep', {'clientEventId': 'evt-s-1', 'startAt': '2026-09-20T18:00:00.000Z', 'endAt': '2026-09-21T01:00:00.000Z', 'kind': 'main'});
    await repo.flush();
    expect(bodies.single['measurements'], hasLength(1));
    expect(bodies.single['sleepSegments'], hasLength(1));
    expect(await db.outboxCount(), 0);
  });

  test('rad etilgan yozuv boshqa qaydlarni navbatda ushlab qolmaydi', () async {
    // R8: server har yozuvni alohida baholaydi; bittasi rad etilsa ham
    // qolganlari qabul qilinadi va navbat tozalanadi.
    late Map<String, dynamic> lastBody;
    final client = MockClient((req) async {
      lastBody = jsonDecode(req.body) as Map<String, dynamic>;
      final completions = (lastBody['completions'] as List).cast<Map<String, dynamic>>();
      return http.Response(
        jsonEncode({
          'applied': completions.where((c) => c['occurrenceId'] != 'gone').map((c) => c['clientEventId']).toList(),
          'duplicates': const [],
          'rejected': completions
              .where((c) => c['occurrenceId'] == 'gone')
              .map((c) => {'clientEventId': c['clientEventId'], 'reason': 'occurrence_not_found'})
              .toList(),
          'conflicts': const [],
        }),
        200,
      );
    });
    final repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: client), db: db);

    await db.enqueue('completion', {
      'clientEventId': 'evt-gone-0001', 'occurrenceId': 'gone', 'status': 'done',
      'recordedAt': '2026-09-21T06:00:00.000Z',
    });
    await db.enqueue('completion', {
      'clientEventId': 'evt-ok-000001', 'occurrenceId': 'live', 'status': 'done',
      'recordedAt': '2026-09-21T06:05:00.000Z',
    });

    final status = await repo.flush();
    expect((lastBody['completions'] as List), hasLength(2));
    expect(status.pending, 0, reason: 'ikkala yozuv ham hal bo‘ldi');
    expect(status.failed, 1, reason: 'rad etilgan yozuv arxivga ko‘chdi');
    expect(status.lastError, contains('qabul qilinmadi'));

    // S7: rad etilgan qaydning MAZMUNI saqlanadi.
    final failed = await repo.failedRecords();
    expect(failed, hasLength(1));
    expect(failed.first.clientEventId, 'evt-gone-0001');
    expect(failed.first.payload['occurrenceId'], 'gone');
    expect(failed.first.reason, 'occurrence_not_found');
    expect(failed.first.kind, 'completion');
  });

  test('rad etilgan qayd restartdan keyin ham saqlanadi va qayta yuboriladi', () async {
    // S7 regressiyasi: durable arxiv + tuzatib qayta yuborish yo‘li.
    final tmp = Directory.systemTemp.createTempSync('stride_failed');
    final path = p.join(tmp.path, 'failed.db');
    await db.close();
    db = await LocalDb.open(path: path);

    // Server `occurrenceId == 'gone'` bo'lgan har qanday yozuvni rad etadi
    // (haqiqiy `/v1/records/sync` xulqi: per-item natija).
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final all = <Map<String, dynamic>>[
        ...(body['completions'] as List).cast<Map<String, dynamic>>(),
        ...(body['measurements'] as List).cast<Map<String, dynamic>>(),
        ...(body['sleepSegments'] as List).cast<Map<String, dynamic>>(),
      ];
      sent.addAll(all);
      final rejected = all.where((e) => e['occurrenceId'] == 'gone').toList();
      final applied = all.where((e) => e['occurrenceId'] != 'gone').toList();
      return http.Response(
        jsonEncode({
          'applied': applied.map((e) => e['clientEventId']).toList(),
          'duplicates': const [], 'conflicts': const [],
          'rejected': rejected
              .map((e) => {'clientEventId': e['clientEventId'], 'reason': 'occurrence_not_found'})
              .toList(),
        }),
        200,
      );
    });
    var repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: client), db: db);

    await db.enqueue('measurement', {
      'clientEventId': 'evt-m-failed01', 'metric': 'weight_kg', 'value': 72.5, 'unit': 'kg',
      'occurrenceId': 'gone', 'recordedAt': '2026-09-21T06:00:00.000Z',
    });
    await db.enqueue('completion', {
      'clientEventId': 'evt-c-failed01', 'occurrenceId': 'gone', 'status': 'done',
      'recordedAt': '2026-09-21T06:00:00.000Z',
    });
    await repo.flush();
    expect(await db.outboxCount(), 0);
    expect(await db.failedCount(), 2);

    // "Ilovani yopib ochish".
    await db.close();
    db = await LocalDb.open(path: path);
    repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: client), db: db);

    final restored = await repo.failedRecords();
    expect(restored, hasLength(2));
    final completion = restored.firstWhere((r) => r.kind == 'completion');
    expect(completion.payload['occurrenceId'], 'gone');

    // Boshqa sessiyaga bog‘lab qayta yuborish.
    final after = await repo.retryFailed(completion.id, occurrenceId: 'live');
    expect(after.failed, 1, reason: 'faqat bittasi qayta yuborildi');
    expect(sent.any((c) => c['occurrenceId'] == 'live'), isTrue);

    // Qolganini o‘chirish.
    final measurement = (await repo.failedRecords()).single;
    final done = await repo.discardFailed(measurement.id);
    expect(done.failed, 0);

    tmp.deleteSync(recursive: true);
  });


  test('chiqishda lokal ma’lumot tozalanadi', () async {
    await db.set('token', 'x');
    await db.cacheOccurrences([_occ('occ-1')], forDate: '2026-09-21');
    await db.enqueue('completion', {'a': 1});
    await db.wipe();
    expect(await db.occurrencesFor('2026-09-21'), isEmpty);
    expect(await db.outboxCount(), 0);
    expect(await db.get('token'), isNull);
  });
}

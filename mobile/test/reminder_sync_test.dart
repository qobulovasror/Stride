import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stride/data/api_client.dart';
import 'package:stride/data/local_db.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/state/reminder_service.dart';

/// S6 regressiyasi: eslatma rejasi uchun kerakli oyna SERVERDAN yuklanishi kerak.
/// Odatiy UI faqat bugungi kunni keshga oladi.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalDb db;
  setUp(() async {
    db = await LocalDb.open(path: inMemoryDatabasePath);
  });
  tearDown(() async => db.close());

  String iso(DateTime d) => isoOf(d);

  Map<String, dynamic> occ(String id, String date, String time, {String key = 'mashq'}) => {
        'id': id, 'plan_id': 'p', 'action_stable_key': key,
        'scheduled_date': date, 'scheduled_time': '$time:00', 'duration_min': 20,
        'status': 'planned', 'title': 'Ertalabki kuch mashqi', 'domain': 'exercise',
        'is_rest': false, 'has_conflict': false, 'moved_count': 0, 'events': const [],
      };

  test('bo‘sh lokal bazada ham ertangi sessiya uchun eslatma tuziladi', () async {
    final today = DateTime.now();
    final tomorrow = today.add(const Duration(days: 1));
    final calls = <String>[];
    final client = MockClient((req) async {
      calls.add(req.url.path);
      if (req.url.path == '/v1/occurrences') {
        return http.Response(jsonEncode({'occurrences': [occ('occ-tomorrow', iso(tomorrow), '07:00')]}), 200);
      }
      if (req.url.path == '/v1/settings/reminders') {
        return http.Response(
          jsonEncode({'reminders': [{'channel': 'daily_action', 'enabled': true, 'quiet_from': null, 'quiet_to': null, 'lead_min': 10}]}),
          200,
        );
      }
      return http.Response('{}', 200);
    });
    final repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: client), db: db);

    expect(await db.occurrencesBetween(iso(today), iso(tomorrow)), isEmpty);

    final plan = await buildReminderSyncPlan(
      repo: repo, db: db, now: DateTime(today.year, today.month, today.day, 23, 0),
    );

    expect(calls, contains('/v1/occurrences'), reason: 'interval serverdan yuklanadi');
    expect(plan, hasLength(1));
    expect(plan.first.occurrenceId, 'occ-tomorrow');
    // Sessiya lokal bazaga ham keshlandi (offline uchun).
    expect(await db.occurrencesBetween(iso(tomorrow), iso(tomorrow)), hasLength(1));
  });

  test('internet yo‘q bo‘lsa keshdan foydalanadi', () async {
    final today = DateTime.now();
    final tomorrow = today.add(const Duration(days: 1));
    // Avval keshni to'ldiramiz.
    final okClient = MockClient((req) async {
      if (req.url.path == '/v1/occurrences') {
        return http.Response(jsonEncode({'occurrences': [occ('occ-cached', iso(tomorrow), '07:00')]}), 200);
      }
      return http.Response(jsonEncode({'reminders': const []}), 200);
    });
    final warm = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: okClient), db: db);
    await buildReminderSyncPlan(repo: warm, db: db, now: today);

    final offline = MockClient((req) async => throw const _Offline());
    final repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: offline), db: db);
    final plan = await buildReminderSyncPlan(
      repo: repo, db: db, now: DateTime(today.year, today.month, today.day, 23, 0),
    );
    expect(plan, hasLength(1));
    expect(plan.first.occurrenceId, 'occ-cached');
  });

  test('sozlamalar keshlanadi — offline holatda ham qo‘llanadi', () async {
    final today = DateTime.now();
    final tomorrow = today.add(const Duration(days: 1));
    final okClient = MockClient((req) async {
      if (req.url.path == '/v1/occurrences') {
        return http.Response(jsonEncode({'occurrences': [occ('occ-1', iso(tomorrow), '23:00')]}), 200);
      }
      return http.Response(
        jsonEncode({'reminders': [{'channel': 'daily_action', 'enabled': true, 'quiet_from': '22:30:00', 'quiet_to': '07:00:00', 'lead_min': 10}]}),
        200,
      );
    });
    final warm = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: okClient), db: db);
    await buildReminderSyncPlan(repo: warm, db: db, now: today);

    final offline = MockClient((req) async => throw const _Offline());
    final repo = Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: offline), db: db);
    final plan = await buildReminderSyncPlan(
      repo: repo, db: db, now: DateTime(today.year, today.month, today.day, 8, 0),
    );
    // 23:00 - 10 daqiqa = 22:50, jim vaqt boshlangan -> ertangi 07:00 ga suriladi.
    expect(plan, hasLength(1));
    expect(plan.first.at.hour, 7);
  });
}

class _Offline implements Exception {
  const _Offline();
}

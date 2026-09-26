import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stride/data/api_client.dart';
import 'package:stride/data/local_db.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/state/reminder_service.dart';

/// T2/T3 regressiyalari: interval (`/v1/occurrences`) yo'li lokal keshga
/// yozganda tafsilotlarni yo'qotmasligi va serverda yo'q sessiyani qoldirmasligi kerak.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalDb db;
  setUp(() async => db = await LocalDb.open(path: inMemoryDatabasePath));
  tearDown(() async => db.close());

  String iso(DateTime d) => isoOf(d);

  /// `/v1/today` shakli: barcha tafsilotlar bilan.
  Map<String, dynamic> fullOcc(String id, String date, {List<Map<String, dynamic>> events = const []}) => {
        'id': id, 'plan_id': 'p', 'action_stable_key': 'mashq',
        'scheduled_date': date, 'scheduled_time': '07:00:00', 'duration_min': 20,
        'status': 'planned', 'title': 'Ertalabki kuch mashqi', 'domain': 'exercise',
        'purpose': 'Kuchni oshirish',
        'why_for_you': 'Yelka og‘rig‘i uchun',
        'why_is_ai_guess': false,
        'how_steps': [
          {'text': 'Yelka pressi', 'quantity': '3x8'},
          {'text': 'Cho‘kkalash', 'quantity': '3x10'},
        ],
        'planned_quantity': {
          'exercises': [
            {'name': 'Yelka pressi', 'sets': 3, 'reps': 8, 'weightKg': 8}
          ]
        },
        'equipment': 'Gantel',
        'preparation': 'Kiyinish',
        'constraint_note': 'Yelkani ayash',
        'minimal_variant': 'Faqat bitta yondashuv',
        'tracked_metrics': [
          {'key': 'weight_kg', 'label': 'Og‘irlik', 'unit': 'kg', 'kind': 'number'}
        ],
        'locked_by_user': false,
        'origin_id': 'src-1',
        'is_rest': false, 'has_conflict': false, 'moved_count': 0,
        'events': events,
      };

  /// Eski/qisqa interval javobi: faqat `o.*` + `title`, `domain`.
  Map<String, dynamic> shortOcc(String id, String date) => {
        'id': id, 'plan_id': 'p', 'action_stable_key': 'mashq',
        'scheduled_date': date, 'scheduled_time': '07:00:00', 'duration_min': 20,
        'status': 'planned', 'title': 'Ertalabki kuch mashqi', 'domain': 'exercise',
        'is_rest': false, 'has_conflict': false, 'moved_count': 0,
      };

  /// `http.Response` sukut bo'yicha latin1 kodlaydi — o'zbekcha matn uchun utf-8 kerak.
  http.Response jsonRes(Map<String, dynamic> body) => http.Response(
        jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Repository repoWith(MockClient client) =>
      Repository(api: ApiClient(baseUrl: 'https://test', token: 't', inner: client), db: db);

  test('T2 — qisqa interval javobi bugungi sessiyaning tafsilotlarini o‘chirmaydi', () async {
    final today = iso(DateTime.now());
    final client = MockClient((req) async {
      if (req.url.path == '/v1/today') {
        return jsonRes({
          'date': today,
          'occurrences': [
            fullOcc('occ-1', today, events: [
              {'id': 'e-1', 'status': 'done', 'difficulty': 3, 'recordedAt': '2026-09-21T07:20:00.000Z'}
            ])
          ],
        });
      }
      if (req.url.path == '/v1/occurrences') {
        return jsonRes({'occurrences': [shortOcc('occ-1', today)]});
      }
      return jsonRes(const {});
    });
    final repo = repoWith(client);

    final loaded = await repo.today(today);
    expect(loaded.single.howSteps, hasLength(2));

    // Eslatmalarni yangilash interval yo'lini ishlatadi.
    await repo.range(today, iso(DateTime.now().add(const Duration(days: 7))));

    final cached = (await db.occurrencesFor(today)).single;
    expect(cached.howSteps, hasLength(2), reason: 'yo‘riqnoma saqlanadi');
    expect(cached.plannedQuantity?['exercises'], isA<List>());
    expect(cached.purpose, 'Kuchni oshirish');
    expect(cached.whyForYou, 'Yelka og‘rig‘i uchun');
    expect(cached.originId, 'src-1');
    expect(cached.trackedMetrics, hasLength(1));
    expect(cached.minimalVariant, 'Faqat bitta yondashuv');
    expect(cached.events, hasLength(1), reason: 'qaydlar keshda qoladi');
  });

  test('T2 — faqat intervaldan kelgan ertangi sessiya ham tafsilotli bo‘ladi', () async {
    final tomorrow = iso(DateTime.now().add(const Duration(days: 1)));
    final client = MockClient((req) async {
      if (req.url.path == '/v1/occurrences') {
        return jsonRes({'occurrences': [fullOcc('occ-t', tomorrow)]});
      }
      return jsonRes(const {});
    });

    await repoWith(client).range(tomorrow, tomorrow);
    final cached = (await db.occurrencesFor(tomorrow)).single;
    expect(cached.howSteps, hasLength(2));
    expect(cached.plannedQuantity, isNotNull);
    expect(cached.purpose, isNotNull);
  });

  test('T3 — serverda olib tashlangan sessiya keshdan va eslatmadan chiqadi', () async {
    final today = DateTime.now();
    final tomorrow = iso(today.add(const Duration(days: 1)));
    var removed = false;
    final client = MockClient((req) async {
      if (req.url.path == '/v1/occurrences') {
        final list = removed ? const [] : [fullOcc('occ-gone', tomorrow)];
        return jsonRes({'occurrences': list});
      }
      if (req.url.path == '/v1/settings/reminders') {
        return http.Response(
          jsonEncode({'reminders': [{'channel': 'daily_action', 'enabled': true, 'quiet_from': null, 'quiet_to': null, 'lead_min': 10}]}),
          200,
        );
      }
      return jsonRes(const {});
    });
    final repo = repoWith(client);

    final first = await buildReminderSyncPlan(repo: repo, db: db, now: today);
    expect(first, hasLength(1));

    // Amal MCP yoki boshqa mijoz orqali olib tashlandi.
    removed = true;
    final second = await buildReminderSyncPlan(repo: repo, db: db, now: today);
    expect(second, isEmpty, reason: 'eski signal qolmaydi');
    expect(await db.occurrencesBetween(tomorrow, tomorrow), isEmpty);
  });

  test('T3 — tarmoq xatosida kesh tozalanmaydi', () async {
    final today = DateTime.now();
    final tomorrow = iso(today.add(const Duration(days: 1)));
    final ok = MockClient((req) async {
      if (req.url.path == '/v1/occurrences') {
        return jsonRes({'occurrences': [fullOcc('occ-keep', tomorrow)]});
      }
      return jsonRes({'reminders': const []});
    });
    await repoWith(ok).range(iso(today), tomorrow);

    final offline = MockClient((req) async => throw const _Offline());
    final list = await repoWith(offline).range(iso(today), tomorrow);
    expect(list, hasLength(1));
    expect((await db.occurrencesBetween(tomorrow, tomorrow)).single.id, 'occ-keep');
  });

  test('T3 — navbatdagi qayd va qoralama bor sessiya keshda qoladi', () async {
    final today = DateTime.now();
    final tomorrow = iso(today.add(const Duration(days: 1)));
    var removed = false;
    final client = MockClient((req) async {
      if (req.url.path == '/v1/occurrences') {
        return jsonRes({'occurrences': removed ? const [] : [fullOcc('occ-pending', tomorrow)]});
      }
      return jsonRes({'reminders': const []});
    });
    final repo = repoWith(client);
    await repo.range(iso(today), tomorrow);

    // Offline qayd va qoralama: server javobi ularni bilmaydi.
    await db.enqueue('completion', {
      'clientEventId': 'evt-pending-01', 'occurrenceId': 'occ-pending', 'status': 'done',
      'recordedAt': DateTime.now().toIso8601String(),
    });
    await db.saveDraft(SessionDraft(occurrenceId: 'occ-pending', startedAt: DateTime.now(), note: 'yarimda'));

    removed = true;
    await repo.range(iso(today), tomorrow);

    expect(await db.occurrencesBetween(tomorrow, tomorrow), hasLength(1),
        reason: 'navbatdagi qayd bog‘langan sessiya o‘chirilmaydi');
    expect(await db.outboxCount(), 1);
    expect((await db.draft('occ-pending'))?.note, 'yarimda');
  });
}

class _Offline implements Exception {
  const _Offline();
}

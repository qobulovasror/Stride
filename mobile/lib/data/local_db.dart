import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../domain/models.dart';

/// Telefondagi SQLite. Serverdagi reja snapshot'i + offline navbat + sessiya qoralamalari.
/// Server haqiqat manbai; bu yerda offline o'qish va yozish navbati saqlanadi.
class LocalDb {
  LocalDb._(this.db);
  final Database db;

  static Future<LocalDb> open({String? path}) async {
    final dir = path ?? p.join(await getDatabasesPath(), 'stride.db');
    final d = await openDatabase(
      dir,
      version: 4,
      onConfigure: (db) => db.execute('pragma foreign_keys = on'),
      onUpgrade: (db, from, to) async {
        if (from < 2) await db.execute(_failedRecordsDdl);
        if (from < 3) await db.execute('alter table outbox add column next_attempt_at text');
        if (from < 4) await db.execute('alter table occurrences add column cue text');
      },
      onCreate: (db, _) async {
        await db.execute('create table kv (k text primary key, v text not null)');
        await db.execute('''
          create table occurrences (
            id text primary key, plan_id text not null, action_stable_key text not null,
            scheduled_date text not null, scheduled_time text, duration_min integer,
            status text not null, title text not null, domain text,
            purpose text, why_for_you text, why_is_ai_guess integer default 0,
            how_steps text, planned_quantity text, equipment text, preparation text,
            constraint_note text, minimal_variant text, cue text, tracked_metrics text,
            locked_by_user integer default 0, origin_id text,
            is_rest integer default 0, has_conflict integer default 0,
            moved_count integer default 0, events text)''');
        await db.execute('create index occ_date on occurrences (scheduled_date)');
        await db.execute('''
          create table outbox (
            id integer primary key autoincrement, kind text not null, payload text not null,
            created_at text not null, attempts integer not null default 0, last_error text,
            next_attempt_at text)''');
        await db.execute('''
          create table session_drafts (
            occurrence_id text primary key, state text not null, updated_at text not null)''');
        await db.execute('''
          create table plans_cache (
            id text primary key, title text not null, goal_title text, goal_status text,
            version_no integer, priority integer, snapshot text)''');
        await db.execute('''
          create table proposals_cache (
            id text primary key, plan_id text, title text, summary text, status text,
            origin text, payload text, created_at text)''');
        await db.execute(_failedRecordsDdl);
      },
    );
    return LocalDb._(d);
  }

  /// Server qabul qilmagan qaydlar. Navbatdan chiqariladi, lekin **yo'qotilmaydi**:
  /// foydalanuvchi ularni ko'rishi, qayta yuborishi yoki o'chirishi mumkin.
  static const _failedRecordsDdl = '''
    create table failed_records (
      id integer primary key autoincrement,
      kind text not null,
      payload text not null,
      reason text,
      failed_at text not null)''';

  // ---------------------------------------------------------------- kv

  Future<String?> get(String key) async {
    final r = await db.query('kv', where: 'k = ?', whereArgs: [key], limit: 1);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  Future<void> set(String key, String value) =>
      db.insert('kv', {'k': key, 'v': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> remove(String key) => db.delete('kv', where: 'k = ?', whereArgs: [key]);

  /// "Vaqt kam" bilan yengil variantga o'tkazilgan sessiyalar. Bu faqat tanlov — qayd emas:
  /// natija foydalanuvchi haqiqatan bajargandan keyin yoziladi.
  /// `{sessiyaId: sana}` — tanlov faqat o'sha sana uchun; sessiya ko'chirilsa amal qilmaydi.
  Future<Map<String, String>> minimalChoices() async {
    final raw = await get('minimal_choices');
    if (raw == null) return {};
    final decoded = jsonDecode(raw);
    return decoded is Map ? decoded.map((k, v) => MapEntry('$k', '$v')) : {};
  }

  Future<void> chooseMinimal(Iterable<ActionOccurrence> items, {required String today}) async {
    final all = await minimalChoices()
      ..removeWhere((_, date) => date.compareTo(today) < 0) // o'tgan kunlar tozalanadi
      ..addAll({for (final o in items) o.id: o.scheduledDate});
    await set('minimal_choices', jsonEncode(all));
  }

  // -------------------------------------------------------- occurrences

  /// Qisqa (tafsilotsiz) javobda yangilanadigan ustunlar. Qolganlari keshda qoladi.
  static const _summaryColumns = [
    'plan_id', 'action_stable_key', 'scheduled_date', 'scheduled_time', 'duration_min',
    'status', 'title', 'domain', 'is_rest', 'has_conflict', 'moved_count',
  ];

  Future<void> _put(DatabaseExecutor t, ActionOccurrence o) async {
    final row = o.toCache();
    if (o.detailed) {
      await t.insert('occurrences', row, conflictAlgorithm: ConflictAlgorithm.replace);
      return;
    }
    // Tafsilotsiz javob mavjud qatorning yo'riqnomasi, miqdori va qaydlarini o'chirmaydi.
    final n = await t.update('occurrences', {for (final k in _summaryColumns) k: row[k]},
        where: 'id = ?', whereArgs: [o.id]);
    if (n == 0) await t.insert('occurrences', row, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> cacheOccurrences(List<ActionOccurrence> list, {String? forDate}) async {
    await db.transaction((t) async {
      if (forDate != null) {
        await t.delete('occurrences', where: 'scheduled_date = ?', whereArgs: [forDate]);
      }
      for (final o in list) {
        await _put(t, o);
      }
    });
  }

  /// Muvaffaqiyatli server javobini oraliqning lokal holati bilan moslaydi:
  /// javobda yo'q sessiyalar keshdan chiqadi. `keepIds` — navbatdagi qayd yoki
  /// qoralama bog'langan sessiyalar; ular o'chirilmaydi.
  Future<void> syncRange(
    String from, String to, List<ActionOccurrence> list, {
    Set<String> keepIds = const {},
  }) async {
    await db.transaction((t) async {
      final fresh = list.map((o) => o.id).toSet();
      final existing = await t.query('occurrences',
          columns: ['id'], where: 'scheduled_date between ? and ?', whereArgs: [from, to]);
      final stale = existing
          .map((e) => e['id'] as String)
          .where((id) => !fresh.contains(id) && !keepIds.contains(id))
          .toList();
      if (stale.isNotEmpty) {
        await t.delete('occurrences',
            where: 'id in (${List.filled(stale.length, '?').join(',')})', whereArgs: stale);
      }
      for (final o in list) {
        await _put(t, o);
      }
    });
  }

  /// Lokal ishi tugamagan sessiyalar: navbatdagi qayd yoki saqlangan qoralama.
  Future<Set<String>> busyOccurrenceIds() async {
    final out = <String>{};
    for (final r in await db.query('outbox', columns: ['payload'])) {
      final p = jsonDecode(r['payload'] as String);
      if (p is Map && p['occurrenceId'] is String) out.add(p['occurrenceId'] as String);
    }
    for (final r in await db.query('session_drafts', columns: ['occurrence_id'])) {
      out.add(r['occurrence_id'] as String);
    }
    return out;
  }

  Future<List<ActionOccurrence>> occurrencesFor(String date) async {
    final r = await db.query('occurrences', where: 'scheduled_date = ?', whereArgs: [date],
        orderBy: 'scheduled_time is null, scheduled_time, title');
    return r.map((e) => ActionOccurrence.fromCache(e)).toList();
  }

  Future<List<ActionOccurrence>> occurrencesBetween(String from, String to) async {
    final r = await db.query('occurrences',
        where: 'scheduled_date between ? and ?', whereArgs: [from, to], orderBy: 'scheduled_date');
    return r.map((e) => ActionOccurrence.fromCache(e)).toList();
  }

  Future<void> markLocalStatus(String occurrenceId, String status, Map<String, dynamic> event) async {
    final r = await db.query('occurrences', where: 'id = ?', whereArgs: [occurrenceId], limit: 1);
    if (r.isEmpty) return;
    final events = (jsonDecode(r.first['events'] as String? ?? '[]') as List).toList()..add(event);
    await db.update('occurrences', {'status': status, 'events': jsonEncode(events)},
        where: 'id = ?', whereArgs: [occurrenceId]);
  }

  // ------------------------------------------------------------ outbox

  Future<int> enqueue(String kind, Map<String, dynamic> payload) => db.insert('outbox', {
        'kind': kind, 'payload': jsonEncode(payload), 'created_at': DateTime.now().toIso8601String(),
      });

  /// `onlyDue` — faqat backoff muddati kelgan yozuvlar (fondagi avtomatik yuborish uchun).
  Future<List<OutboxItem>> pendingOutbox({int limit = 100, bool onlyDue = false, DateTime? now}) async {
    final r = onlyDue
        ? await db.query('outbox',
            where: 'next_attempt_at is null or next_attempt_at <= ?',
            whereArgs: [(now ?? DateTime.now()).toUtc().toIso8601String()], orderBy: 'id', limit: limit)
        : await db.query('outbox', orderBy: 'id', limit: limit);
    return r
        .map((e) => OutboxItem(
              id: e['id'] as int, kind: e['kind'] as String,
              payload: Map<String, dynamic>.from(jsonDecode(e['payload'] as String) as Map),
              createdAt: DateTime.parse(e['created_at'] as String),
              attempts: e['attempts'] as int? ?? 0, lastError: e['last_error'] as String?,
            ))
        .toList();
  }

  Future<int> outboxCount() async =>
      Sqflite.firstIntValue(await db.rawQuery('select count(*) from outbox')) ?? 0;

  Future<void> dropOutbox(List<int> ids) async {
    if (ids.isEmpty) return;
    await db.delete('outbox', where: 'id in (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
  }

  // ---------------------------------------------------- failed records

  Future<void> moveToFailed(List<OutboxItem> items, Map<String, String> reasons) async {
    if (items.isEmpty) return;
    await db.transaction((t) async {
      for (final i in items) {
        await t.insert('failed_records', {
          'kind': i.kind,
          'payload': jsonEncode(i.payload),
          'reason': reasons['${i.payload['clientEventId']}'] ?? 'rejected',
          'failed_at': DateTime.now().toIso8601String(),
        });
      }
    });
  }

  Future<List<FailedRecord>> failedRecords() async {
    final r = await db.query('failed_records', orderBy: 'id desc', limit: 200);
    return r
        .map((e) => FailedRecord(
              id: e['id'] as int,
              kind: e['kind'] as String,
              payload: Map<String, dynamic>.from(jsonDecode(e['payload'] as String) as Map),
              reason: e['reason'] as String? ?? '',
              failedAt: DateTime.parse(e['failed_at'] as String),
            ))
        .toList();
  }

  Future<int> failedCount() async =>
      Sqflite.firstIntValue(await db.rawQuery('select count(*) from failed_records')) ?? 0;

  Future<void> dropFailed(int id) => db.delete('failed_records', where: 'id = ?', whereArgs: [id]);

  /// Qaydni tuzatib yoki o'zgartirmasdan navbatga qaytaradi.
  Future<void> requeueFailed(int id, {Map<String, dynamic>? payload}) async {
    final r = await db.query('failed_records', where: 'id = ?', whereArgs: [id], limit: 1);
    if (r.isEmpty) return;
    final row = r.first;
    final body = payload ?? Map<String, dynamic>.from(jsonDecode(row['payload'] as String) as Map);
    await db.transaction((t) async {
      await t.insert('outbox', {
        'kind': row['kind'], 'payload': jsonEncode(body),
        'created_at': DateTime.now().toIso8601String(),
      });
      await t.delete('failed_records', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Eksponensial backoff: 5 s, 10 s, 20 s … eng ko'pi 30 daqiqa.
  static Duration backoff(int attempts) {
    final s = 5 * (1 << attempts.clamp(0, 16));
    return Duration(seconds: s > 1800 ? 1800 : s);
  }

  Future<void> markOutboxError(List<OutboxItem> items, String error, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    await db.transaction((tx) async {
      for (final i in items) {
        await tx.rawUpdate(
          'update outbox set attempts = attempts + 1, last_error = ?, next_attempt_at = ? where id = ?',
          [error, t.add(backoff(i.attempts)).toUtc().toIso8601String(), i.id],
        );
      }
    });
  }

  // --------------------------------------------------- session drafts

  Future<void> saveDraft(SessionDraft d) => db.insert(
        'session_drafts',
        {'occurrence_id': d.occurrenceId, 'state': jsonEncode(d.toJson()), 'updated_at': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<SessionDraft?> draft(String occurrenceId) async {
    final r = await db.query('session_drafts', where: 'occurrence_id = ?', whereArgs: [occurrenceId], limit: 1);
    if (r.isEmpty) return null;
    return SessionDraft.fromJson(Map<String, dynamic>.from(jsonDecode(r.first['state'] as String) as Map));
  }

  Future<List<SessionDraft>> allDrafts() async {
    final r = await db.query('session_drafts', orderBy: 'updated_at desc');
    return r
        .map((e) => SessionDraft.fromJson(Map<String, dynamic>.from(jsonDecode(e['state'] as String) as Map)))
        .toList();
  }

  Future<void> dropDraft(String occurrenceId) =>
      db.delete('session_drafts', where: 'occurrence_id = ?', whereArgs: [occurrenceId]);

  // ------------------------------------------------------------ cache

  Future<void> cachePlans(List<Map<String, dynamic>> plans) async {
    await db.transaction((t) async {
      await t.delete('plans_cache');
      for (final pl in plans) {
        await t.insert('plans_cache', {
          'id': pl['id'], 'title': pl['title'], 'goal_title': pl['goal_title'],
          'goal_status': pl['goal_status'], 'version_no': pl['version_no'],
          'priority': pl['priority'], 'snapshot': jsonEncode(pl),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<PlanSummary>> cachedPlans() async {
    final r = await db.query('plans_cache', orderBy: 'priority, title');
    return r
        .map((e) => PlanSummary.fromJson(Map<String, dynamic>.from(jsonDecode(e['snapshot'] as String) as Map)))
        .toList();
  }

  Future<void> cachePlanSnapshot(String planId, Map<String, dynamic> snapshot) =>
      set('plan_snapshot:$planId', jsonEncode(snapshot));

  Future<Map<String, dynamic>?> cachedPlanSnapshot(String planId) async {
    final raw = await get('plan_snapshot:$planId');
    return raw == null ? null : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> cacheProposals(List<Map<String, dynamic>> list) async {
    await db.transaction((t) async {
      await t.delete('proposals_cache');
      for (final x in list) {
        await t.insert('proposals_cache', {
          'id': x['id'], 'plan_id': x['plan_id'], 'title': x['title'], 'summary': x['summary'],
          'status': x['status'], 'origin': x['origin'], 'payload': jsonEncode(x),
          'created_at': x['created_at']?.toString(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<ChangeProposal>> cachedProposals() async {
    final r = await db.query('proposals_cache', orderBy: 'created_at desc');
    return r
        .map((e) => ChangeProposal.fromJson(Map<String, dynamic>.from(jsonDecode(e['payload'] as String) as Map)))
        .toList();
  }

  /// Chiqishda yoki hisobni o'chirishda lokal ma'lumotni tozalash.
  Future<void> wipe() async {
    await db.transaction((t) async {
      for (final table in [
        'occurrences', 'outbox', 'failed_records', 'session_drafts',
        'plans_cache', 'proposals_cache', 'kv',
      ]) {
        await t.delete(table);
      }
    });
  }

  Future<void> close() => db.close();
}

import 'dart:async';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import '../domain/models.dart';
import 'api_client.dart';
import 'local_db.dart';

const _uuid = Uuid();

class SyncStatus {
  const SyncStatus({
    required this.pending,
    required this.online,
    this.lastSyncedAt,
    this.lastError,
    this.failed = 0,
  });
  final int pending;
  final bool online;
  final DateTime? lastSyncedAt;
  final String? lastError;

  /// Server qabul qilmagan va lokal saqlanib turgan qaydlar soni.
  /// Ular yo'qolmaydi: foydalanuvchi ko'rishi, qayta yuborishi yoki o'chirishi mumkin.
  final int failed;
}

/// Offline-first repozitoriy: avval lokal SQLite, keyin server.
/// Yozuvlar doim navbatga tushadi va `clientEventId` bilan idempotent yuboriladi.
class Repository {
  Repository({required this.api, required this.db});

  final ApiClient api;
  final LocalDb db;

  bool _online = true;
  DateTime? _lastSyncedAt;
  String? _lastError;

  bool get isOnline => _online;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  Future<SyncStatus> status() async => SyncStatus(
        pending: await db.outboxCount(), online: _online,
        lastSyncedAt: _lastSyncedAt, lastError: _lastError,
        failed: await db.failedCount(),
      );

  // ------------------------------------------------------------- bugun

  /// Avval keshdan qaytaradi, keyin serverdan yangilaydi. Internet yo'q bo'lsa kesh qoladi.
  Future<List<ActionOccurrence>> today(String date, {bool refresh = true}) async {
    if (refresh) {
      try {
        final r = await api.getJson('/v1/today', query: {'date': date});
        final list = (r['occurrences'] as List)
            .map((e) => ActionOccurrence.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        await db.syncRange(date, date, list, keepIds: await db.busyOccurrenceIds());
        _online = true;
        _lastSyncedAt = DateTime.now();
        await db.set('last_sync', _lastSyncedAt!.toIso8601String());
      } on ApiException catch (e) {
        _online = !e.isOffline;
        _lastError = e.message;
      }
    }
    return db.occurrencesFor(date);
  }

  Future<List<ActionOccurrence>> range(String from, String to) async {
    try {
      final r = await api.getJson('/v1/occurrences', query: {'from': from, 'to': to});
      final list = (r['occurrences'] as List)
          .map((e) => ActionOccurrence.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      // Muvaffaqiyatli javob shu oraliqning haqiqati: serverda yo'q sessiya
      // keshdan ham, eslatmadan ham chiqadi (lokal ishi tugamaganlari qoladi).
      await db.syncRange(from, to, list, keepIds: await db.busyOccurrenceIds());
      _online = true;
    } on ApiException catch (e) {
      _online = !e.isOffline;
    }
    return db.occurrencesBetween(from, to);
  }

  // ------------------------------------------------------------ qaydlar

  /// Natijani lokal yozadi va navbatga qo'yadi. Qayta yuborish dublikat bermaydi.
  Future<void> recordCompletion({
    required String occurrenceId,
    required String status,
    Map<String, dynamic>? actualPayload,
    int? difficulty,
    String? note,
  }) async {
    final event = {
      'clientEventId': 'evt-${_uuid.v4()}',
      'occurrenceId': occurrenceId,
      'status': status,
      'actualPayload': ?actualPayload,
      'difficulty': ?difficulty,
      if (note != null && note.isNotEmpty) 'note': note,
      'recordedAt': DateTime.now().toUtc().toIso8601String(),
      'deviceId': await _deviceId(),
    };
    await db.markLocalStatus(occurrenceId, status, {
      'status': status, 'actualPayload': actualPayload, 'difficulty': difficulty,
      'note': note, 'recordedAt': event['recordedAt'], 'pending': true,
    });
    await db.enqueue('completion', event);
    await db.dropDraft(occurrenceId);
    // Offline-first: foydalanuvchi tarmoqni kutmaydi; yuborish fonda.
    _flushInBackground();
  }

  /// Fondagi yuborish xatosi (DB, kutilmagan javob) ilovani yiqitmaydi — navbat saqlanadi.
  void _flushInBackground() => unawaited(flush(onlyDue: true).then((_) {}, onError: (_) {}));

  Future<void> recordMeasurement({
    required String metric, required double value, required String unit, String? occurrenceId,
  }) async {
    await db.enqueue('measurement', {
      'clientEventId': 'evt-${_uuid.v4()}', 'metric': metric, 'value': value, 'unit': unit,
      'occurrenceId': ?occurrenceId,
      'recordedAt': DateTime.now().toUtc().toIso8601String(),
    });
    _flushInBackground();
  }

  Future<void> recordSleep({
    required DateTime startAt, required DateTime endAt, String kind = 'main', int? quality, String? note,
  }) async {
    await db.enqueue('sleep', {
      'clientEventId': 'evt-${_uuid.v4()}',
      'startAt': startAt.toUtc().toIso8601String(),
      'endAt': endAt.toUtc().toIso8601String(),
      'kind': kind,
      'quality': ?quality,
      if (note != null && note.isNotEmpty) 'note': note,
    });
    _flushInBackground();
  }

  /// Bir vaqtda faqat bitta yuborish: aks holda bitta yozuv ikki marta yuboriladi
  /// yoki rad etilgan qayd arxivga ikki marta tushadi. Barcha nusxalar uchun umumiy.
  static Future<void> _flushChain = Future.value();

  /// Navbatni serverga yuboradi. Xato bo'lsa navbat saqlanadi.
  /// `onlyDue` — fondagi avtomatik chaqiruv: backoff muddati kelmagan yozuvlar kutadi.
  /// Foydalanuvchi o'zi yangilasa (pastga tortish) hammasi darhol yuboriladi.
  Future<SyncStatus> flush({bool onlyDue = false}) {
    final run = _flushChain.then((_) => _flushNow(onlyDue));
    _flushChain = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<SyncStatus> _flushNow(bool onlyDue) async {
    final items = await db.pendingOutbox(onlyDue: onlyDue);
    if (items.isEmpty) return status();
    final completions = items.where((i) => i.kind == 'completion').toList();
    final measurements = items.where((i) => i.kind == 'measurement').toList();
    final sleeps = items.where((i) => i.kind == 'sleep').toList();
    try {
      final res = await api.post('/v1/records/sync', {
        'completions': completions.map((e) => e.payload).toList(),
        'measurements': measurements.map((e) => e.payload).toList(),
        'sleepSegments': sleeps.map((e) => e.payload).toList(),
      });
      // Server yozuvlarni alohida-alohida baholaydi: bittasi rad etilsa ham
      // qolganlari qabul qilinadi. Navbatdan faqat hal bo'lganlarini o'chiramiz.
      if (res['applied'] == null && res['duplicates'] == null && res['rejected'] == null) {
        // Kutilmagan javob: hech narsa tasdiqlanmagan — navbat saqlanadi.
        throw ApiException(500, 'bad_response', 'Server javobi tushunarsiz');
      }
      final settled = <String>{
        ...((res['applied'] as List?) ?? const []).map((e) => '$e'),
        ...((res['duplicates'] as List?) ?? const []).map((e) => '$e'),
      };
      final rejectedList = ((res['rejected'] as List?) ?? const []).whereType<Map>().toList();
      final rejectedReasons = {
        for (final r in rejectedList) '${r['clientEventId']}': '${r['reason'] ?? 'rejected'}',
      };
      settled.addAll(rejectedReasons.keys);

      // Rad etilgan yozuv navbatdan chiqadi, lekin YO'QOLMAYDI:
      // mazmuni va sababi bilan lokal arxivga ko'chiriladi.
      final rejectedItems = items
          .where((i) => rejectedReasons.containsKey('${i.payload['clientEventId']}'))
          .toList();
      await db.moveToFailed(rejectedItems, rejectedReasons);

      final done = items
          .where((i) => settled.contains('${i.payload['clientEventId']}'))
          .map((e) => e.id)
          .toList();
      await db.dropOutbox(done);
      final unsettled = items.where((i) => !settled.contains('${i.payload['clientEventId']}')).toList();
      if (unsettled.isNotEmpty) await db.markOutboxError(unsettled, 'Server tasdiqlamadi');
      _online = true;
      _lastError = rejectedReasons.isEmpty
          ? null
          : '${rejectedReasons.length} ta qayd qabul qilinmadi (sessiya rejadan olib tashlangan bo\u2018lishi mumkin)';
      _lastSyncedAt = DateTime.now();
      await db.set('last_sync', _lastSyncedAt!.toIso8601String());
    } on ApiException catch (e) {
      _online = !e.isOffline;
      _lastError = e.message;
      await db.markOutboxError(items, e.message);
    } catch (e) {
      // Kutilmagan javob shakli va h.k.: navbat saqlanadi, keyinroq qayta urinadi.
      _lastError = 'Yuborishda xato: $e';
      await db.markOutboxError(items, _lastError!);
    }
    return status();
  }

  Future<List<FailedRecord>> failedRecords() => db.failedRecords();

  /// Rad etilgan qaydni boshqa sessiyaga bog'lab yoki o'zgartirmasdan qayta yuborish.
  Future<SyncStatus> retryFailed(int id, {String? occurrenceId}) async {
    final list = await db.failedRecords();
    final rec = list.where((r) => r.id == id).firstOrNull;
    if (rec == null) return status();
    final payload = Map<String, dynamic>.from(rec.payload);
    if (occurrenceId != null) payload['occurrenceId'] = occurrenceId;
    await db.requeueFailed(id, payload: payload);
    return flush();
  }

  Future<SyncStatus> discardFailed(int id) async {
    await db.dropFailed(id);
    return status();
  }

  Future<String> _deviceId() async {
    var id = await db.get('device_id');
    if (id == null) {
      id = _uuid.v4();
      await db.set('device_id', id);
    }
    return id;
  }

  // -------------------------------------------------------------- reja

  Future<List<PlanSummary>> plans() async {
    try {
      final r = await api.getJson('/v1/plans');
      final raw = (r['plans'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      await db.cachePlans(raw);
      _online = true;
    } on ApiException catch (e) {
      _online = !e.isOffline;
    }
    return db.cachedPlans();
  }

  Future<Map<String, dynamic>?> planDetail(String planId) async {
    try {
      final r = await api.getJson('/v1/plans/$planId');
      await db.cachePlanSnapshot(planId, r);
      _online = true;
      return r;
    } on ApiException catch (e) {
      _online = !e.isOffline;
      return db.cachedPlanSnapshot(planId);
    }
  }

  Future<List<ChangeProposal>> proposals({String? status}) async {
    try {
      final r = await api.getJson('/v1/proposals', query: status == null ? null : {'status': status});
      final raw = (r['proposals'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      await db.cacheProposals(raw);
      _online = true;
    } on ApiException catch (e) {
      _online = !e.isOffline;
    }
    final all = await db.cachedProposals();
    return status == null ? all : all.where((p) => p.status == status).toList();
  }

  Future<Map<String, dynamic>> proposalDetail(String id) => api.getJson('/v1/proposals/$id');

  Future<Map<String, dynamic>> decideProposal(
    String id, {
    required bool accept,
    String? declineReason,
    String? declinePersistence,
    List<int>? selectedOps,
  }) =>
      api.post('/v1/proposals/$id/decide', {
        'decision': accept ? 'accept' : 'reject',
        'declineReason': ?declineReason,
        'declinePersistence': ?declinePersistence,
        'selectedOps': ?selectedOps,
      });

  // ---------------------------------------------------- maqsad, vaqt, manba, tuzatish, tiklash

  Future<List<Map<String, dynamic>>> plansRaw() async =>
      ((await api.getJson('/v1/plans'))['plans'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  Future<void> patchGoal(String id, Map<String, dynamic> body) => api.patch('/v1/goals/$id', body);
  Future<int?> dailyCapacity() async => (await api.getJson('/v1/settings/daily-capacity'))['minutes'] as int?;
  Future<void> setDailyCapacity(int? minutes) => api.put('/v1/settings/daily-capacity', {'minutes': minutes});
  Future<Map<String, dynamic>> weekLoad() => api.getJson('/v1/plans/load');
  Future<List<Map<String, dynamic>>> sources() async =>
      ((await api.getJson('/v1/sources'))['sources'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  Future<void> patchSource(String id, Map<String, dynamic> body) => api.patch('/v1/sources/$id', body);
  Future<List<Map<String, dynamic>>> sourceAffected(String id) async =>
      ((await api.getJson('/v1/sources/$id/affected'))['affectedActions'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  Future<void> correctRecord(String occurrenceId, Map<String, dynamic> body) =>
      api.post('/v1/records/$occurrenceId/correct', body);
  Future<Map<String, dynamic>> restore(Map<String, dynamic> exported) => api.post('/v1/me/restore', exported);

  Future<void> rateMessage(String id, bool? helpful) =>
      api.post('/v1/ai/messages/$id/feedback', {'helpful': helpful});

  Future<List<Map<String, dynamic>>> evidence(String occurrenceId) async =>
      ((await api.getJson('/v1/occurrences/$occurrenceId/evidence'))['claims'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  Future<Map<String, dynamic>> editPlan(String planId, List<Map<String, dynamic>> ops, String reason,
          {String scope = 'future_occurrences'}) =>
      api.post('/v1/plans/$planId/edit', {'ops': ops, 'reason': reason, 'scope': scope});

  Future<Map<String, dynamic>> previewEdit(String planId, List<Map<String, dynamic>> ops) =>
      api.post('/v1/plans/$planId/preview', {'ops': ops});

  Future<Map<String, dynamic>> planVersions(String planId) => api.getJson('/v1/plans/$planId/versions');

  Future<Map<String, dynamic>> rollback(String planId, String versionId) =>
      api.post('/v1/plans/$planId/rollback', {'versionId': versionId});

  Future<Map<String, dynamic>> moveOccurrence(String occurrenceId, String toDate) =>
      api.post('/v1/occurrences/$occurrenceId/move', {'toDate': toDate});

  Future<Map<String, dynamic>> markRest(String occurrenceId) =>
      api.post('/v1/occurrences/$occurrenceId/rest');

  Future<Map<String, dynamic>> resolveConflict(String occurrenceId, String keepEventId) =>
      api.post('/v1/records/resolve-conflict', {'occurrenceId': occurrenceId, 'keepEventId': keepEventId});

  // ------------------------------------------------------------ import

  Future<Map<String, dynamic>> startImport(String content, String mime, {String? label}) =>
      api.post('/v1/imports', {'content': content, 'mime': mime, 'sourceLabel': ?label});

  Future<Map<String, dynamic>> importDetail(String id) => api.getJson('/v1/imports/$id');

  Future<Map<String, dynamic>> activateImport(String id, Map<String, dynamic> decisions) =>
      api.post('/v1/imports/$id/activate', decisions);

  // ---------------------------------------------------------------- AI

  Future<Map<String, dynamic>> aiStatus() => api.getJson('/v1/ai/status');
  Future<Map<String, dynamic>> chat(String message, {String? planId}) =>
      api.post('/v1/ai/chat', {'message': message, 'planId': ?planId});
  Future<Map<String, dynamic>> chatHistory() => api.getJson('/v1/ai/messages');
  Future<Map<String, dynamic>> aiContext() => api.getJson('/v1/ai/context');
  Future<Map<String, dynamic>> weeklyReview(String planId) => api.post('/v1/ai/review', {'planId': planId});

  // -------------------------------------------------------- statistika

  Future<Map<String, dynamic>> stats({String? from, String? to, String? planId}) => api.getJson(
        '/v1/stats/summary',
        query: {'from': ?from, 'to': ?to, 'planId': ?planId},
      );

  Future<Map<String, dynamic>> knowledge({String? query, String? actionKey}) => api.getJson(
        '/v1/knowledge',
        query: {if (query != null && query.isNotEmpty) 'q': query, 'actionKey': ?actionKey},
      );

  Future<Map<String, dynamic>> origin(String id) => api.getJson('/v1/origins/$id');
  Future<Map<String, dynamic>> connections() => api.getJson('/v1/connections');
  Future<void> revokeConnection(String id) => api.delete('/v1/connections/$id');
  Future<Map<String, dynamic>> consents() => api.getJson('/v1/consents');
  Future<void> setConsent(String scope, bool granted) => api.put('/v1/consents', {'scope': scope, 'granted': granted});
  Future<Map<String, dynamic>> reminderSettings() => api.getJson('/v1/settings/reminders');
  Future<void> saveReminder(Map<String, dynamic> body) => api.put('/v1/settings/reminders', body);
  Future<Map<String, dynamic>> exportAll() => api.getJson('/v1/me/export');
  Future<void> deleteAccount() => api.delete('/v1/me', {'confirm': 'DELETE'});
  Future<Map<String, dynamic>> me() => api.getJson('/v1/me');

  Future<Map<String, dynamic>> prayerTimes(String from, String to) =>
      api.getJson('/v1/prayer/times', query: {'from': from, 'to': to});
  Future<Map<String, dynamic>> createPrayerSchedule(Map<String, dynamic> body) =>
      api.post('/v1/prayer/schedule', body);
  Future<Map<String, dynamic>> savePrayerTimes(Map<String, dynamic> body) =>
      api.post('/v1/prayer/times', body);

  String encode(Object o) => const JsonEncoder.withIndent('  ').convert(o);
}

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/api_client.dart';
import '../data/local_db.dart';
import '../data/repository.dart';
import '../notifications/reminder_plan.dart';
import '../notifications/reminders.dart';
import 'providers.dart';

const _kReminderSettings = 'reminder_settings';

/// Eslatma sozlamalari lokal keshlanadi: internet bo'lmaganda ham
/// rejalashtirish ishlashi kerak.
Future<ReminderSettings> loadReminderSettings(Repository repo, LocalDb db, {String channel = 'daily_action'}) async {
  try {
    final r = await repo.reminderSettings();
    await db.set(_kReminderSettings, jsonEncode(r['reminders']));
  } on ApiException {
    // offline — keshdan foydalanamiz
  }
  final raw = await db.get(_kReminderSettings);
  final list = raw == null ? const [] : (jsonDecode(raw) as List);
  final rows = list
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .where((e) => e['channel'] == channel)
      .toList();
  if (rows.isEmpty) {
    // Haftalik sharh standart holatda o'chiq (server ham shunday yaratadi).
    return ReminderSettings(channel: channel, enabled: channel != 'weekly_review', quietFrom: '22:30', quietTo: '07:00');
  }
  return ReminderSettings.fromJson(rows.first);
}

/// Eslatma rejasi uchun kerakli oynani yuklaydi va rejani tuzadi.
///
/// Muhim: bu yerda **serverdan interval yuklanadi** (`Repository.range`), chunki
/// odatiy UI faqat bugungi kunni keshga oladi — aks holda ertangi sessiyalar uchun
/// hech qachon signal yozilmaydi. Tarmoq bo'lmasa mavjud kesh ishlatiladi.
Future<List<ScheduledReminder>> buildReminderSyncPlan({
  required Repository repo,
  required LocalDb db,
  DateTime? now,
  int days = 7,
}) async {
  final settings = await loadReminderSettings(repo, db);
  final today = todayIso();
  final until = isoOf(DateTime.parse(today).add(Duration(days: days)));
  // `range` javobni lokal bazaga keshlaydi va offline holatda keshdan qaytaradi.
  final occurrences = await repo.range(today, until);
  final t = now ?? DateTime.now();
  final weekly = buildWeeklyReviewReminder(
    settings: await loadReminderSettings(repo, db, channel: 'weekly_review'), now: t,
  );
  return [
    ...buildReminderPlan(occurrences: occurrences, settings: settings, now: t),
    ...buildDigestReminders(occurrences: occurrences, settings: settings, now: t),
    ?weekly,
  ];
}

/// Sessiyalar yoki sozlamalar o'zgarganda chaqiriladi.
/// Idempotent: barqaror identifikatorlar tufayli qayta chaqiruv dublikat bermaydi.
Future<int> syncReminders(Ref ref) async {
  final db = ref.read(localDbProvider);
  final repo = ref.read(repositoryProvider);
  await Reminders.instance.refreshPermission();
  if (Reminders.instance.permission == ReminderPermission.denied) {
    // Ruxsat rad etilgan: signallar qo'yilmaydi, ilova to'liq ishlashda davom etadi.
    await Reminders.instance.cancelAll();
    return 0;
  }
  final plan = await buildReminderSyncPlan(repo: repo, db: db);
  return Reminders.instance.sync(plan);
}

/// Qaysi joylarda qayta rejalash kerakligini bitta joyda ushlab turamiz.
final reminderSyncProvider = Provider<Future<int> Function()>((ref) => () => syncReminders(ref));

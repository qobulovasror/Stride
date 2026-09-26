import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'reminder_plan.dart';

enum ReminderPermission { granted, denied, unknown }

const _snoozeMinutes = 15;

/// Surilgan eslatma sarlavhasi — `sync` uni rejada bo'lmasa ham o'chirmaydi.
const snoozeTitle = 'Keyinga surilgan amal';

/// Surilgan eslatmaning o'z ID si: rejadagi (asl vaqti o'tgan) eslatma bilan to'qnashmaydi.
int snoozeIdFor(String occurrenceId) => reminderIdFor('snooze:$occurrenceId');

/// Ilova yopiq yoki fonda bo'lganda bildirishnoma tugmasi shu yerga keladi (alohida isolate).
/// "Keyinga surish" UI ochmasdan 15 daqiqaga qayta rejalashtiradi.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse r) async {
  final payload = r.payload;
  if (r.actionId != 'snooze' || payload == null || payload.isEmpty) return;
  try {
    tzdata.initializeTimeZones();
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    await plugin.zonedSchedule(
      id: snoozeIdFor(payload),
      title: snoozeTitle,
      body: 'Davom ettirishga tayyormisiz?',
      scheduledDate: tz.TZDateTime.now(tz.UTC).add(const Duration(minutes: _snoozeMinutes)),
      notificationDetails: Reminders.detailsFor('daily_action', actionable: true),
      payload: payload,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  } catch (e) {
    debugPrint('background snooze failed: $e');
  }
}

/// Lokal eslatmalar. Ruxsat rad etilsa ilova ishlashda davom etadi.
/// Aniq vaqtli signal (exact alarm) alohida ruxsat talab qiladi — biz oddiy
/// eslatma bilan cheklanamiz va "daqiqasiga aniq" va'da bermaymiz.
class Reminders {
  Reminders._();
  static final instance = Reminders._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  ReminderPermission _permission = ReminderPermission.unknown;

  /// Bildirishnoma bosilganda ochilishi kerak bo'lgan sessiya.
  final ValueNotifier<String?> pendingOccurrenceId = ValueNotifier<String?>(null);

  ReminderPermission get permission => _permission;
  bool get isReady => _ready;

  static const _channels = [
    (id: 'daily_action', name: 'Kundalik amallar', desc: 'Navbatdagi amal haqida eslatma'),
    (id: 'session', name: 'Sessiya', desc: 'Boshlangan sessiyani davom ettirish'),
    (id: 'weekly_review', name: 'Haftalik sharh', desc: 'Haftalik yakun eslatmasi'),
  ];

  Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: _onResponse,
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      for (final ch in _channels) {
        await android?.createNotificationChannel(
          AndroidNotificationChannel(ch.id, ch.name, description: ch.desc, importance: Importance.defaultImportance),
        );
      }
      // Ilova bildirishnoma bosilishi orqali ochilgan bo'lsa, o'sha amalni ochamiz.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final payload = launch!.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) pendingOccurrenceId.value = payload;
      }
      _ready = true;
    } catch (e) {
      // Test muhitida yoki plagin yo'q platformada ilova ishlashda davom etadi.
      debugPrint('Reminders init skipped: $e');
    }
  }

  void _onResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    // "Keyinga surish" doim fon isolate'da (notificationTapBackground) bajariladi.
    if (response.actionId == 'snooze') return;
    pendingOccurrenceId.value = payload;
  }


  /// Ruxsat foydasi tushuntirilgandan keyin so'raladi.
  Future<ReminderPermission> requestPermission() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      _permission = granted == true ? ReminderPermission.granted : ReminderPermission.denied;
    } catch (_) {
      _permission = ReminderPermission.unknown;
    }
    return _permission;
  }

  /// OS faqat "yoqilgan/yoqilmagan"ni aytadi — "hali so'ralmagan" va "rad etilgan"
  /// farqini o'zi bermaydi. Shuning uchun so'ralmagan holat `unknown` bo'lib qoladi
  /// va foydalanuvchiga baribir "Ruxsat berish" tugmasi ko'rsatiladi.
  Future<ReminderPermission> refreshPermission() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final enabled = await android?.areNotificationsEnabled();
      if (enabled == true) {
        _permission = ReminderPermission.granted;
      } else if (_permission == ReminderPermission.granted) {
        // Avval yoqilgan edi, endi o'chirilgan — bu aniq rad etish.
        _permission = ReminderPermission.denied;
      } else if (_permission == ReminderPermission.unknown) {
        _permission = ReminderPermission.unknown;
      }
    } catch (_) {
      _permission = ReminderPermission.unknown;
    }
    return _permission;
  }

  /// Rejani OS bilan moslaydi: eski signallar olib tashlanadi, yangilari qo'yiladi.
  /// Identifikatorlar barqaror bo'lgani uchun takroriy chaqiruv dublikat bermaydi.
  Future<int> sync(List<ScheduledReminder> plan) async {
    if (!_ready) return 0;
    if (_permission == ReminderPermission.denied) {
      // Ruxsat yo'q — eski signallarni tozalaymiz, ilova ishlashda davom etadi.
      await cancelAll();
      return 0;
    }
    try {
      final pending = await _plugin.pendingNotificationRequests();
      final wanted = {for (final r in plan) r.id: r};
      for (final p in pending) {
        // Foydalanuvchi o'zi surgan eslatma rejada yo'q (asl vaqti o'tgan), lekin saqlanadi.
        if (!wanted.containsKey(p.id) && p.title != snoozeTitle) await _plugin.cancel(id: p.id);
      }
      for (final r in plan) {
        await _scheduleOne(r);
      }
      return plan.length;
    } catch (e) {
      debugPrint('Reminders sync failed: $e');
      return 0;
    }
  }

  Future<void> _scheduleOne(ScheduledReminder r) async {
    if (!_ready) return;
    final when = tz.TZDateTime.from(r.at, tz.local);
    if (!when.isAfter(tz.TZDateTime.now(tz.local))) return;
    try {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: when,
        notificationDetails: detailsFor(r.channel, actionable: r.occurrenceId.isNotEmpty),
        payload: r.occurrenceId,
        // Aniq vaqtli signal ruxsatiga tayanmaymiz.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('schedule failed: $e');
    }
  }

  /// Yig'ma va haftalik eslatma aniq sessiyaga bog'lanmagan — tugmalarsiz.
  /// "Boshlash" ilovani ochadi (showsUserInterface), "Keyinga surish" fonda ishlaydi.
  static NotificationDetails detailsFor(String channel, {required bool actionable}) => NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          _channels.firstWhere((c) => c.id == channel, orElse: () => _channels.first).name,
          actions: actionable
              ? const [
                  AndroidNotificationAction('start', 'Boshlash', showsUserInterface: true),
                  AndroidNotificationAction('snooze', 'Keyinga surish', cancelNotification: true),
                ]
              : null,
        ),
      );

  Future<List<int>> pendingIds() async {
    if (!_ready) return const [];
    try {
      return (await _plugin.pendingNotificationRequests()).map((e) => e.id).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> cancelAll() async {
    if (!_ready) return;
    await _plugin.cancelAll();
  }
}


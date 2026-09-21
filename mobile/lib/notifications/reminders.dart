import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

enum ReminderPermission { granted, denied, unknown }

/// Lokal eslatmalar. Ruxsat rad etilsa ilova ishlashda davom etadi.
/// Aniq vaqtli signal (exact alarm) alohida ruxsat talab qiladi — biz oddiy
/// eslatma bilan cheklanamiz va "daqiqasiga aniq" va'da bermaymiz.
class Reminders {
  Reminders._();
  static final instance = Reminders._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  ReminderPermission _permission = ReminderPermission.unknown;

  ReminderPermission get permission => _permission;

  static const _channels = [
    (id: 'daily_action', name: 'Kundalik amallar', desc: 'Navbatdagi amal haqida eslatma'),
    (id: 'session', name: 'Sessiya', desc: 'Boshlangan sessiyani davom ettirish'),
    (id: 'weekly_review', name: 'Haftalik sharh', desc: 'Haftalik yakun eslatmasi'),
  ];

  Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      for (final ch in _channels) {
        await android?.createNotificationChannel(
          AndroidNotificationChannel(ch.id, ch.name, description: ch.desc, importance: Importance.defaultImportance),
        );
      }
      _ready = true;
    } catch (e) {
      // Test muhitida yoki plagin yo'q platformada ilova ishlashda davom etadi.
      debugPrint('Reminders init skipped: $e');
    }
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

  /// Jim vaqt oralig'iga tushgan eslatma keyingi ruxsat etilgan vaqtga suriladi.
  static DateTime applyQuietHours(DateTime at, String? quietFrom, String? quietTo) {
    if (quietFrom == null || quietTo == null) return at;
    int mins(String hhmm) {
      final p = hhmm.split(':');
      return int.parse(p[0]) * 60 + int.parse(p[1]);
    }

    final t = at.hour * 60 + at.minute;
    final from = mins(quietFrom), to = mins(quietTo);
    final inQuiet = from <= to ? (t >= from && t < to) : (t >= from || t < to);
    if (!inQuiet) return at;
    final target = DateTime(at.year, at.month, at.day, to ~/ 60, to % 60);
    return target.isAfter(at) ? target : target.add(const Duration(days: 1));
  }

  Future<void> scheduleActionReminder({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    String channel = 'daily_action',
    String? payload,
  }) async {
    if (!_ready || _permission == ReminderPermission.denied) return;
    final when = tz.TZDateTime.from(at, tz.local);
    if (when.isBefore(tz.TZDateTime.now(tz.local))) return;
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel, _channels.firstWhere((c) => c.id == channel).name,
            actions: const [
              AndroidNotificationAction('start', 'Boshlash'),
              AndroidNotificationAction('snooze', 'Keyinga surish'),
            ],
          ),
        ),
        payload: payload,
        // Aniq vaqtli signal ruxsatiga tayanmaymiz.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('schedule failed: $e');
    }
  }

  Future<void> cancelAll() async {
    if (!_ready) return;
    await _plugin.cancelAll();
  }
}

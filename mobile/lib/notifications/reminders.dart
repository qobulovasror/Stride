import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'reminder_plan.dart';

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
    if (response.actionId == 'snooze') {
      // Keyinga surish: 15 daqiqadan keyin ayni sessiya uchun qayta eslatamiz.
      unawaited(_snooze(payload, response.id));
      return;
    }
    pendingOccurrenceId.value = payload;
  }

  Future<void> _snooze(String occurrenceId, int? id) async {
    await _scheduleOne(ScheduledReminder(
      id: id ?? reminderIdFor(occurrenceId),
      occurrenceId: occurrenceId,
      title: 'Keyinga surilgan amal',
      body: 'Davom ettirishga tayyormisiz?',
      at: DateTime.now().add(const Duration(minutes: 15)),
      channel: 'daily_action',
    ));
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
        if (!wanted.containsKey(p.id)) await _plugin.cancel(id: p.id);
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
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            r.channel,
            _channels.firstWhere((c) => c.id == r.channel, orElse: () => _channels.first).name,
            // Yig'ma va haftalik eslatma aniq sessiyaga bog'lanmagan — tugmalarsiz.
            actions: r.occurrenceId.isEmpty
                ? null
                : const [
                    AndroidNotificationAction('start', 'Boshlash'),
                    AndroidNotificationAction('snooze', 'Keyinga surish'),
                  ],
          ),
        ),
        payload: r.occurrenceId,
        // Aniq vaqtli signal ruxsatiga tayanmaymiz.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('schedule failed: $e');
    }
  }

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

void unawaited(Future<void> f) {}

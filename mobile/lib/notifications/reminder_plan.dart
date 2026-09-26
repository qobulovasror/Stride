import '../domain/models.dart';

/// Bitta rejalashtirilgan eslatma. `id` barqaror: ayni sessiya uchun har doim
/// bir xil bo'ladi, shuning uchun qayta rejalash dublikat yaratmaydi.
class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.occurrenceId,
    required this.title,
    required this.body,
    required this.at,
    required this.channel,
  });

  final int id;
  final String occurrenceId;
  final String title;
  final String body;
  final DateTime at;
  final String channel;

  @override
  String toString() => 'ScheduledReminder($id, $occurrenceId, $at)';
}

class ReminderSettings {
  const ReminderSettings({
    required this.channel,
    required this.enabled,
    this.quietFrom,
    this.quietTo,
    this.leadMin = 10,
  });

  final String channel;
  final bool enabled;

  /// 'HH:MM' ko'rinishida; ikkalasi ham bo'lsa jim oraliq qo'llanadi.
  final String? quietFrom;
  final String? quietTo;
  final int leadMin;

  factory ReminderSettings.fromJson(Map<String, dynamic> j) => ReminderSettings(
        channel: j['channel'] as String,
        enabled: j['enabled'] == true,
        quietFrom: (j['quiet_from'] as String?)?.substring(0, 5),
        quietTo: (j['quiet_to'] as String?)?.substring(0, 5),
        leadMin: j['lead_min'] as int? ?? 10,
      );
}

/// Sessiya identifikatoridan barqaror 31-bitli ID (Android `notificationId`).
int reminderIdFor(String occurrenceId) {
  var hash = 0;
  for (final unit in occurrenceId.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  // 0 ni ishlatmaymiz: ba'zi platformalarda maxsus ma'noga ega.
  return hash == 0 ? 1 : hash;
}

int _minutesOf(String hhmm) {
  final p = hhmm.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}

/// Jim vaqt oralig'iga tushgan eslatma keyingi ruxsat etilgan vaqtga suriladi.
/// Yarim tundan o'tadigan oraliq ham qo'llab-quvvatlanadi (masalan 22:30–07:00).
DateTime applyQuietHours(DateTime at, String? quietFrom, String? quietTo) {
  if (quietFrom == null || quietTo == null) return at;
  final t = at.hour * 60 + at.minute;
  final from = _minutesOf(quietFrom), to = _minutesOf(quietTo);
  if (from == to) return at;
  final inQuiet = from <= to ? (t >= from && t < to) : (t >= from || t < to);
  if (!inQuiet) return at;
  final target = DateTime(at.year, at.month, at.day, to ~/ 60, to % 60);
  return target.isAfter(at) ? target : target.add(const Duration(days: 1));
}

/// Eslatma kerakmi: faqat rejalangan, qayd etilmagan va bekor qilinmagan sessiya.
bool needsReminder(ActionOccurrence o) =>
    o.status == 'planned' && !o.isRecorded && !o.isRest && o.scheduledTime != null;

/// Sessiyalar ro'yxatidan eslatmalar rejasini tuzadi.
/// Sof funksiya: platformaga tegmaydi, shuning uchun to'liq test qilinadi.
List<ScheduledReminder> buildReminderPlan({
  required List<ActionOccurrence> occurrences,
  required ReminderSettings settings,
  required DateTime now,
  int maxCount = 20,
}) {
  if (!settings.enabled) return const [];
  final out = <ScheduledReminder>[];

  for (final o in occurrences) {
    if (!needsReminder(o)) continue;
    final parts = o.scheduledTime!.split(':');
    final date = DateTime.parse(o.scheduledDate);
    var at = DateTime(date.year, date.month, date.day, int.parse(parts[0]), int.parse(parts[1]))
        .subtract(Duration(minutes: settings.leadMin));
    at = applyQuietHours(at, settings.quietFrom, settings.quietTo);
    if (!at.isAfter(now)) continue;

    out.add(ScheduledReminder(
      id: reminderIdFor(o.id),
      occurrenceId: o.id,
      title: o.title,
      body: [
        o.scheduledTime!,
        if (o.durationMin != null) '${o.durationMin} daqiqa',
        if (o.cue != null && o.cue!.isNotEmpty) o.cue!,
      ].join(' · '),
      at: at,
      channel: settings.channel,
    ));
  }

  out.sort((a, b) => a.at.compareTo(b.at));
  return out.length <= maxCount ? out : out.sublist(0, maxCount);
}

/// Vaqti belgilanmagan amallar uchun kuniga bitta yig'ma eslatma (BCT 7.1): aks holda ular
/// umuman eslatilmaydi. Bosilganda ilova ochiladi (aniq sessiyaga bog'lanmagan).
List<ScheduledReminder> buildDigestReminders({
  required List<ActionOccurrence> occurrences,
  required ReminderSettings settings,
  required DateTime now,
  String at = '09:00',
}) {
  if (!settings.enabled) return const [];
  final byDate = <String, List<ActionOccurrence>>{};
  for (final o in occurrences) {
    if (o.status == 'planned' && !o.isRecorded && !o.isRest && o.scheduledTime == null) {
      (byDate[o.scheduledDate] ??= []).add(o);
    }
  }
  final out = <ScheduledReminder>[];
  for (final e in byDate.entries) {
    final d = DateTime.parse(e.key);
    var when = DateTime(d.year, d.month, d.day, _minutesOf(at) ~/ 60, _minutesOf(at) % 60);
    when = applyQuietHours(when, settings.quietFrom, settings.quietTo);
    if (!when.isAfter(now)) continue;
    final titles = e.value.map((o) => o.cue != null && o.cue!.isNotEmpty ? '${o.title} (${o.cue})' : o.title).toList();
    out.add(ScheduledReminder(
      id: reminderIdFor('digest:${e.key}'),
      occurrenceId: '',
      title: 'Bugun vaqti belgilanmagan ${titles.length} ta amal',
      body: titles.take(3).join(' · ') + (titles.length > 3 ? ' …' : ''),
      at: when,
      channel: settings.channel,
    ));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// Haftalik sharh eslatmasi (BCT 1.5): yakshanba kechqurun, jim vaqtga moslab.
ScheduledReminder? buildWeeklyReviewReminder({
  required ReminderSettings settings,
  required DateTime now,
  String at = '19:00',
}) {
  if (!settings.enabled) return null;
  var d = DateTime(now.year, now.month, now.day, _minutesOf(at) ~/ 60, _minutesOf(at) % 60);
  while (d.weekday != DateTime.sunday || !d.isAfter(now)) {
    d = DateTime(d.year, d.month, d.day + 1, d.hour, d.minute);
  }
  final when = applyQuietHours(d, settings.quietFrom, settings.quietTo);
  final key = '${when.year}-${when.month}-${when.day}';
  return ScheduledReminder(
    id: reminderIdFor('weekly:$key'),
    occurrenceId: '',
    title: 'Haftalik sharh',
    body: 'Hafta qanday o‘tdi? Natijalarni ko‘rib, keyingi haftani moslang.',
    at: when,
    channel: settings.channel,
  );
}

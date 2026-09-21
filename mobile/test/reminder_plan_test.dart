import 'package:flutter_test/flutter_test.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/notifications/reminder_plan.dart';

ActionOccurrence occ({
  String id = 'occ-1',
  String date = '2026-09-21',
  String? time = '07:00',
  String status = 'planned',
  bool rest = false,
  List<Map<String, dynamic>> events = const [],
}) =>
    ActionOccurrence(
      id: id, planId: 'p', actionStableKey: 'k', scheduledDate: date, scheduledTime: time,
      durationMin: 20, status: status, title: 'Ertalabki kuch mashqi', domain: 'exercise',
      isRest: rest, events: events,
    );

const enabled = ReminderSettings(channel: 'daily_action', enabled: true, leadMin: 10);

void main() {
  final now = DateTime(2026, 9, 21, 5, 0);

  group('jim vaqtlar', () {
    it2('oraliqdan tashqarida o‘zgarmaydi', () {
      final at = DateTime(2026, 9, 21, 8, 0);
      expect(applyQuietHours(at, '22:30', '07:00'), at);
    });

    it2('yarim tundan o‘tadigan oraliqda keyingi ruxsat etilgan vaqtga suriladi', () {
      final at = DateTime(2026, 9, 21, 23, 40);
      expect(applyQuietHours(at, '22:30', '07:00'), DateTime(2026, 9, 22, 7, 0));
    });

    it2('ertalabki jim vaqtda o‘sha kunning tugash vaqtiga suriladi', () {
      final at = DateTime(2026, 9, 21, 5, 30);
      expect(applyQuietHours(at, '22:30', '07:00'), DateTime(2026, 9, 21, 7, 0));
    });

    it2('jim vaqt sozlanmagan bo‘lsa tegilmaydi', () {
      final at = DateTime(2026, 9, 21, 23, 40);
      expect(applyQuietHours(at, null, null), at);
    });
  });

  group('eslatmalar rejasi', () {
    it2('lead vaqti qo‘llanadi', () {
      final plan = buildReminderPlan(occurrences: [occ()], settings: enabled, now: now);
      expect(plan, hasLength(1));
      expect(plan.first.at, DateTime(2026, 9, 21, 6, 50));
      expect(plan.first.occurrenceId, 'occ-1');
    });

    it2('qayd etilgan sessiyaga eslatma yo‘q', () {
      final plan = buildReminderPlan(
        occurrences: [occ(events: const [{'id': 'e1', 'status': 'done'}])],
        settings: enabled, now: now,
      );
      expect(plan, isEmpty);
    });

    it2('dam olish va vaqtsiz sessiya tashlanadi', () {
      final plan = buildReminderPlan(
        occurrences: [occ(id: 'a', rest: true, status: 'rest'), occ(id: 'b', time: null)],
        settings: enabled, now: now,
      );
      expect(plan, isEmpty);
    });

    it2('o‘tib ketgan vaqt rejalashtirilmaydi', () {
      final plan = buildReminderPlan(
        occurrences: [occ()], settings: enabled, now: DateTime(2026, 9, 21, 12, 0),
      );
      expect(plan, isEmpty);
    });

    it2('kanal o‘chirilgan bo‘lsa hech narsa rejalashtirilmaydi', () {
      final plan = buildReminderPlan(
        occurrences: [occ()],
        settings: const ReminderSettings(channel: 'daily_action', enabled: false),
        now: now,
      );
      expect(plan, isEmpty);
    });

    it2('identifikator barqaror — qayta rejalash dublikat bermaydi', () {
      final a = buildReminderPlan(occurrences: [occ()], settings: enabled, now: now);
      final b = buildReminderPlan(occurrences: [occ()], settings: enabled, now: now);
      expect(a.first.id, b.first.id);
      expect(reminderIdFor('occ-1'), isNot(reminderIdFor('occ-2')));
      expect(reminderIdFor('occ-1'), greaterThan(0));
    });

    it2('jim vaqt sessiya eslatmasiga ham qo‘llanadi', () {
      final plan = buildReminderPlan(
        occurrences: [occ(id: 'kech', time: '23:00')],
        settings: const ReminderSettings(
          channel: 'daily_action', enabled: true, leadMin: 10, quietFrom: '22:30', quietTo: '07:00',
        ),
        now: now,
      );
      expect(plan.first.at, DateTime(2026, 9, 22, 7, 0));
    });

    it2('eng yaqin vaqt bo‘yicha tartiblanadi va soni cheklanadi', () {
      final plan = buildReminderPlan(
        occurrences: [
          occ(id: 'kech', time: '20:00'),
          occ(id: 'erta', time: '07:00'),
          occ(id: 'orta', time: '12:00'),
        ],
        settings: enabled, now: now, maxCount: 2,
      );
      expect(plan.map((r) => r.occurrenceId).toList(), ['erta', 'orta']);
    });
  });
}

/// `it` nomini `test` bilan almashtirmaslik uchun kichik yordamchi.
void it2(String name, void Function() body) => test(name, body);

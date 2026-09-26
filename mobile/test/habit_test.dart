import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stride/data/local_db.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/notifications/reminder_plan.dart';
import 'package:stride/state/device_timezone.dart';

ActionOccurrence _occ(String id, {String? time, String date = '2026-09-28', String? cue}) => ActionOccurrence(
      id: id, planId: 'p', actionStableKey: id, scheduledDate: date, scheduledTime: time,
      status: 'planned', title: 'Amal $id', cue: cue,
    );

const _on = ReminderSettings(channel: 'daily_action', enabled: true, quietFrom: '22:30', quietTo: '07:00');

void main() {
  final now = DateTime(2026, 9, 28, 6, 0); // dushanba

  test('vaqtsiz amallar uchun kuniga bitta yig‘ma eslatma, signal bilan', () {
    final plan = buildDigestReminders(
      occurrences: [_occ('a', cue: 'Nonushtadan keyin'), _occ('b'), _occ('c', time: '07:00'), _occ('d', date: '2026-09-29')],
      settings: _on, now: now,
    );
    expect(plan, hasLength(2));
    expect(plan.first.title, contains('2 ta'));
    expect(plan.first.body, contains('Nonushtadan keyin'));
    expect(plan.first.at, DateTime(2026, 9, 28, 9));
    expect(plan.first.occurrenceId, isEmpty);
  });

  test('vaqtli eslatma matnida signal bor', () {
    final plan = buildReminderPlan(occurrences: [_occ('x', time: '08:00', cue: 'Ishdan oldin')], settings: _on, now: now);
    expect(plan.single.body, contains('Ishdan oldin'));
  });

  test('haftalik sharh — keyingi yakshanba 19:00; o‘chiq bo‘lsa yo‘q', () {
    final r = buildWeeklyReviewReminder(settings: const ReminderSettings(channel: 'weekly_review', enabled: true), now: now)!;
    expect(r.at, DateTime(2026, 10, 4, 19));
    expect(buildWeeklyReviewReminder(settings: const ReminderSettings(channel: 'weekly_review', enabled: false), now: now), isNull);
    // Yakshanba 20:00 dan keyin — keyingi haftaga o'tadi.
    final late = buildWeeklyReviewReminder(settings: const ReminderSettings(channel: 'weekly_review', enabled: true), now: DateTime(2026, 10, 4, 20))!;
    expect(late.at, DateTime(2026, 10, 11, 19));
  });

  group('lokal baza', () {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    late LocalDb db;
    setUp(() async => db = await LocalDb.open(path: inMemoryDatabasePath));
    tearDown(() async => db.close());

    test('cue keshda saqlanadi', () async {
      await db.cacheOccurrences([_occ('k', cue: 'Tushlikdan keyin')], forDate: '2026-09-28');
      expect((await db.occurrencesFor('2026-09-28')).single.cue, 'Tushlikdan keyin');
    });

    test('"Vaqt kam" faqat tanlov — navbatga qayd tushmaydi; o‘tgan kunlar tozalanadi', () async {
      await db.chooseMinimal([_occ('old', date: '2026-09-20')], today: '2026-09-20');
      await db.chooseMinimal([_occ('o1'), _occ('o2')], today: '2026-09-28');
      expect(await db.minimalChoices(), {'o1': '2026-09-28', 'o2': '2026-09-28'});
      expect(await db.outboxCount(), 0);
    });
  });

  test('plagin bo‘lmasa (test) mintaqa noma’lum — serverdagisi bosib yozilmaydi', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await deviceTimezone(), isNull);
  });
}

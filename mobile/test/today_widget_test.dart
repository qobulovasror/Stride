import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/today/today_screen.dart';

/// UI qatlami testi: ma'lumot qatlami (SQLite/HTTP) o'rniga provayderlar
/// bevosita almashtiriladi. Saqlash va sync `local_db_test.dart` da tekshiriladi.
const _date = '2026-09-21';

ActionOccurrence _occ({
  String id = 'occ-1',
  String title = 'Ertalabki kuch mashqi',
  String time = '07:00',
  String status = 'planned',
  bool conflict = false,
  bool rest = false,
  List<Map<String, dynamic>> events = const [],
}) =>
    ActionOccurrence(
      id: id, planId: 'plan-1', actionStableKey: 'ertalabki-kuch-mashqi',
      scheduledDate: _date, scheduledTime: time, durationMin: 20,
      status: status, title: title, domain: 'exercise',
      purpose: 'Kuch va mushak massasini oshirish',
      whyForYou: 'Uyda faqat gantel bor va daraja boshlang‘ich.',
      howSteps: const [
        {'text': 'Isinish', 'quantity': '3 daqiqa'}
      ],
      plannedQuantity: const {
        'exercises': [
          {'name': 'Yelka pressi', 'sets': 3, 'reps': 8}
        ]
      },
      preparation: 'Gantellarni kechqurun tayyorlab qo‘yish',
      constraintNote: 'Uyqu yetmasa yengilroq variant',
      minimalVariant: 'Faqat yelka pressi 2x8',
      isRest: rest, hasConflict: conflict, events: events,
    );

/// Test render view'ini haqiqiy telefon o'lchamiga keltiradi
/// (MediaQuery ni override qilish root view o'lchamini o'zgartirmaydi).
void _setScreen(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Widget _harness({
  required List<ActionOccurrence> items,
  SyncStatus sync = const SyncStatus(pending: 0, online: true),
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
}) =>
    ProviderScope(
      overrides: [
        selectedDateProvider.overrideWith((ref) => _date),
        todayOccurrencesProvider(_date).overrideWith((ref) async => items),
        syncStatusProvider.overrideWith((ref) async => sync),
        sessionDraftsProvider.overrideWith((ref) async => <SessionDraft>[]),
      ],
      child: MaterialApp(
        theme: buildTheme(StridePalette.green, brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: StrideTheme(
            colors: colorsFor(StridePalette.green, brightness),
            child: child!,
          ),
        ),
        home: const TodayScreen(),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  initializeDateFormatting('uz');

  testWidgets('navbatdagi amal nomi, vaqti va boshlash tugmasi ko‘rinadi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: [_occ()]));
    await tester.pumpAndSettle();

    expect(find.text('Ertalabki kuch mashqi'), findsOneWidget);
    expect(find.textContaining('07:00'), findsWidgets);
    expect(find.text('Boshlash'), findsOneWidget);
    // Qanday/Nega/Manba havolasi bor.
    expect(find.textContaining('Qanday'), findsOneWidget);
    // Muhim tayyorgarlik va cheklov qo'shimcha tab ichiga yashirilmaydi.
    expect(find.textContaining('Gantellarni', findRichText: true), findsOneWidget);
    expect(find.textContaining('Uyqu yetmasa', findRichText: true), findsOneWidget);
    // Dekorativ hafta qatori va shior yo'q.
    expect(find.textContaining('Kuchliroq bo‘lish sari'), findsNothing);
  });

  testWidgets('asosiy tugma bosish maydoni 48 dp dan kichik emas', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: [_occ()]));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.widgetWithText(FilledButton, 'Boshlash')).height,
        greaterThanOrEqualTo(48));
    expect(tester.getSize(find.widgetWithText(OutlinedButton, 'Bugunni moslash')).height,
        greaterThanOrEqualTo(48));
  });

  testWidgets('katta shrift va tor ekranda chizishda xato bo‘lmaydi', (tester) async {
    _setScreen(tester, const Size(320, 800));
    await tester.pumpWidget(_harness(
      items: [
        _occ(),
        _occ(id: 'occ-2', time: '23:00',
            title: 'Juda uzun o‘zbekcha amal nomi: kechki uyqu tayyorgarligi va ekran vaqtini kamaytirish'),
      ],
      textScale: 2.0,
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Ertalabki kuch mashqi'), findsOneWidget);
  });

  testWidgets('keng ekranda ham chiziladi', (tester) async {
    _setScreen(tester, const Size(480, 1000));
    await tester.pumpWidget(_harness(items: [_occ()]));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('to‘q mavzuda ham xatosiz chiziladi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: [_occ()], brightness: Brightness.dark));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Boshlash'), findsOneWidget);
  });

  testWidgets('reja bo‘lmasa soxta mazmun emas, bo‘sh holat ko‘rinadi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: []));
    await tester.pumpAndSettle();
    expect(find.textContaining('rejalangan amal yo‘q'), findsOneWidget);
  });

  testWidgets('offline holati va navbatdagi qaydlar soni ko‘rinadi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(
      items: [_occ()],
      sync: const SyncStatus(pending: 3, online: false),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Internet yo‘q'), findsOneWidget);
    expect(find.textContaining('3'), findsWidgets);
    // Saqlangan reja baribir ko'rinadi.
    expect(find.text('Ertalabki kuch mashqi'), findsOneWidget);
  });

  testWidgets('to‘qnashgan qayd jim bosilmaydi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: [
      _occ(conflict: true, status: 'done', events: const [
        {'id': 'e1', 'status': 'done', 'recordedAt': '2026-09-21T06:00:00Z'},
        {'id': 'e2', 'status': 'skipped', 'recordedAt': '2026-09-21T06:05:00Z'},
      ]),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Ikki xil qayd topildi'), findsOneWidget);
  });

  testWidgets('bajarilgan amallar yig‘ilgan holatda turadi va ochiladi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: [
      _occ(),
      _occ(id: 'occ-3', title: 'Nonushta', time: '07:30', status: 'done',
          events: const [{'id': 'e1', 'status': 'done'}]),
    ]));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bugun bajarilgan'), findsOneWidget);
    expect(find.text('Nonushta'), findsNothing);
    await tester.tap(find.textContaining('Bugun bajarilgan'));
    await tester.pumpAndSettle();
    expect(find.text('Nonushta'), findsOneWidget);
  });

  testWidgets('dam olish kuni alohida guruhda va holat belgisi matnli', (tester) async {
    _setScreen(tester, const Size(360, 780));
    await tester.pumpWidget(_harness(items: [_occ(status: 'rest', rest: true)]));
    await tester.pumpAndSettle();
    expect(find.text('Dam olish'), findsWidgets);
  });

  testWidgets('holat belgisi faqat rangga tayanmaydi', (tester) async {
    _setScreen(tester, const Size(360, 1400));
    await tester.pumpWidget(_harness(items: [
      _occ(),
      _occ(id: 'occ-4', title: 'Tez yurish', time: '18:30', status: 'partial',
          events: const [{'id': 'e2', 'status': 'partial'}]),
    ]));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Bugun bajarilgan'));
    await tester.pumpAndSettle();
    // Matnli yorliq + Semantics yorlig'i bor.
    expect(find.text('Qisman bajarildi'), findsWidgets);
  });
}

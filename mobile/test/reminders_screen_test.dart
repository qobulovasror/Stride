import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/state/reminder_service.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/settings/reminders_screen.dart';

class _Repo implements Repository {
  final saved = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> reminderSettings() async => {
        'reminders': [
          {'channel': 'daily_action', 'enabled': true, 'quiet_from': '22:30:00', 'quiet_to': '07:00:00', 'lead_min': 10},
          {'channel': 'weekly_review', 'enabled': false, 'quiet_from': null, 'quiet_to': null, 'lead_min': 10},
        ],
      };
  @override
  Future<void> saveReminder(Map<String, dynamic> body) async => saved.add(body);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('eslatma: necha daqiqa oldin tahrirlanadi, jim vaqt ko‘rinadi, batareya yo‘riqnomasi bor', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 2000);
    addTearDown(tester.view.reset);
    final repo = _Repo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        reminderSyncProvider.overrideWithValue(() async => 0),
      ],
      child: MaterialApp(
        builder: (c, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
        home: const RemindersScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('22:30 – 07:00'), findsOneWidget);
    expect(find.textContaining('Cheklanmagan'), findsOneWidget);
    // Haftalik sharhda "qancha oldin" yo'q — faqat bitta dropdown.
    expect(find.byType(DropdownButton<int>), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 daqiqa').last);
    await tester.pumpAndSettle();
    expect(repo.saved.single, {'channel': 'daily_action', 'enabled': true, 'quietFrom': '22:30', 'quietTo': '07:00', 'leadMin': 30});
  });
}

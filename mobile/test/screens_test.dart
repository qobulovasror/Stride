import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/data/repository.dart';
import 'package:stride/domain/models.dart';
import 'package:stride/state/providers.dart';
import 'package:stride/state/reminder_service.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/ai/proposal_screen.dart';
import 'package:stride/ui/results/results_screen.dart';

Widget _app(Widget home, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildTheme(StridePalette.green, Brightness.light),
        builder: (context, child) => StrideTheme(colors: colorsFor(StridePalette.green, Brightness.light), child: child!),
        home: home,
      ),
    );

/// Faqat ekran chaqiradigan metodlar; qolganlari chaqirilsa test yiqiladi.
class _FakeRepo implements Repository {
  _FakeRepo(this.detail);
  final Map<String, dynamic> detail;
  List<int>? decidedWith;
  bool decided = false;

  @override
  Future<Map<String, dynamic>> proposalDetail(String id) async => detail;

  @override
  Future<Map<String, dynamic>> decideProposal(String id,
      {required bool accept, String? declineReason, String? declinePersistence, List<int>? selectedOps}) async {
    decided = true;
    decidedWith = selectedOps;
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, dynamic> _stats() => {
      'summary': {
        'hasData': true, 'counts': {'done': 3, 'partial': 1, 'skipped': 1}, 'coveragePct': 80,
        'recordedCount': 4, 'expectedRecords': 5, 'notes': <String>[],
      },
      'series': [
        {'bucket': '2026-09-21', 'done': 3, 'partial': 1, 'skipped': 1, 'rest': 0, 'no_record': 0},
      ],
      'dataScope': {'from': '2026-09-01', 'to': '2026-09-28', 'unitNote': 'Sessiya soni'},
      'consistency': {
        'last7': {'days': 7, 'completed': 4, 'expected': 5, 'pct': 80},
        'last28': {'days': 28, 'completed': 10, 'expected': 14, 'pct': 71},
        'byAction': [
          {'stableKey': 'a', 'title': 'Tez yurish', 'domain': 'exercise',
           'last7': {'completed': 1, 'expected': 3, 'pct': 33}, 'last28': {'completed': 2, 'expected': 6, 'pct': 33}},
        ],
      },
      'goal': {'title': 'Kuchliroq bo‘lish', 'outcomeCriterion': '12 haftada 10 ta armashuv', 'status': 'developing'},
    };

void main() {
  testWidgets('Natijalar: maqsad mezoni, izchillik, legenda va reja tanlash', (tester) async {
    // Uzun ekran: ro'yxatning barcha bo'limlari bir vaqtda quriladi.
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 3000);
    addTearDown(tester.view.reset);
    final plans = [
      PlanSummary(id: 'p1', title: 'Reja 1', versionNo: 1, goalTitle: 'Kuch'),
      PlanSummary(id: 'p2', title: 'Reja 2', versionNo: 1, goalTitle: 'Uyqu'),
    ];
    await tester.pumpWidget(_app(const ResultsScreen(), [
      plansProvider.overrideWith((ref) async => plans),
      statsProvider.overrideWith((ref, planId) async => _stats()),
    ]));
    await tester.pumpAndSettle();
    expect(find.textContaining('Natija mezoni: 12 haftada'), findsOneWidget);
    expect(find.textContaining('Oxirgi 7 kun: 5 tadan 4 tasi (80%)'), findsOneWidget);
    expect(find.text('2/6'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsOneWidget);
    // Legenda: ranglar ma'nosi matn bilan (WCAG 1.4.1).
    expect(find.text('Qisman bajarildi'), findsWidgets);
    expect(find.text('Qayd yo‘q'), findsOneWidget); // faqat legendada — ma'lumotda qaydsiz yo'q
  });

  testWidgets('Taklif: bitta operatsiyani olib tashlab qisman qabul qilish', (tester) async {
    final repo = _FakeRepo({
      'proposal': {
        'id': 'pr1', 'title': 'Ikki o‘zgarish', 'summary': 's', 'origin': 'ai_chat', 'status': 'pending',
        'scope': 'future_occurrences', 'effective_from': '2026-09-28', 'assumptions': <String>[], 'unverified_claims': <Map>[],
      },
      'diff': {'addedActions': [], 'removedActions': [], 'changedActions': [
        {'title': 'Tez yurish', 'fields': [{'field': 'plannedQuantity', 'before': {'minutes': 20}, 'after': {'minutes': 22}}]},
      ]},
      'warnings': <Map>[], 'isStale': false, 'canAccept': true,
      'opSummaries': ['Tez yurish: davomiylik o‘zgaradi', 'Nonushta: nomi o‘zgaradi'],
    });
    await tester.pumpWidget(_app(const ProposalScreen(proposalId: 'pr1'), [
      repositoryProvider.overrideWithValue(repo),
      reminderSyncProvider.overrideWithValue(() async => 0),
    ]));
    await tester.pumpAndSettle();
    // O'qiladigan diff: xom JSON emas.
    expect(find.textContaining('22 daqiqa'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tester.tap(find.text('Nonushta: nomi o‘zgaradi'));
    await tester.pump();
    expect(find.text('Tanlanganini qabul qilish'), findsOneWidget);
    await tester.tap(find.text('Tanlanganini qabul qilish'));
    await tester.pumpAndSettle();
    expect(repo.decided, isTrue);
    expect(repo.decidedWith, [0]);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/models.dart';
import '../l10n/strings.dart';
import '../notifications/reminders.dart';
import '../state/providers.dart';
import '../state/reminder_service.dart';
import 'today/action_detail_screen.dart';
import 'ai/ai_screen.dart';
import 'plan/plan_screen.dart';
import 'results/results_screen.dart';
import 'today/today_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, this.initialIndex = 0});
  final int initialIndex;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  late int _index = widget.initialIndex;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Reminders.instance.pendingOccurrenceId.addListener(_openPendingNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Ilova ochilishi — foydalanuvchi harakati: kutayotgan hamma qayd yuboriladi.
      await ref.read(repositoryProvider).flush().catchError((_) => ref.read(repositoryProvider).status());
      // `syncReminders` kerakli oynani o'zi serverdan yuklaydi, shuning uchun
      // Bugun ekranining yuklashi bilan poygalashmaydi.
      await ref.read(reminderSyncProvider)();
      if (!mounted) return;
      await _openPendingNotification();
    });
  }

  @override
  void dispose() {
    Reminders.instance.pendingOccurrenceId.removeListener(_openPendingNotification);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Bildirishnoma bosilganda aynan o'sha amal ochiladi.
  Future<void> _openPendingNotification() async {
    final id = Reminders.instance.pendingOccurrenceId.value;
    if (id == null || !mounted) return;
    Reminders.instance.pendingOccurrenceId.value = null;

    final db = ref.read(localDbProvider);
    final today = todayIso();
    final list = await db.occurrencesBetween(today, isoOf(DateTime.parse(today).add(const Duration(days: 7))));
    ActionOccurrence? match;
    for (final o in list) {
      if (o.id == id) match = o;
    }
    if (!mounted) return;
    setState(() => _index = 0);
    if (match == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ActionDetailScreen(occurrence: match!)),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ilova qaytganda navbatdagi qaydlar yuboriladi.
    if (state == AppLifecycleState.resumed) {
      ref.read(repositoryProvider).flush().catchError((_) => ref.read(repositoryProvider).status()).then((_) async {
        if (!mounted) return;
        ref.invalidate(syncStatusProvider);
        await ref.read(reminderSyncProvider)();
        await _openPendingNotification();
      });
    }
  }

  static const _pages = [TodayScreen(), PlanScreen(), AiScreen(), ResultsScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(bottom: false, child: IndexedStack(index: _index, children: _pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: S.today),
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: S.plan),
          NavigationDestination(icon: Icon(Icons.forum_outlined), selectedIcon: Icon(Icons.forum), label: S.ai),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: S.results),
        ],
      ),
    );
  }
}

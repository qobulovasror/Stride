import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import 'import_screen.dart';
import 'knowledge_screen.dart';
import 'manual_plan_screen.dart';
import 'plan_detail_screen.dart';

class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);
    return Scaffold(
      backgroundColor: context.c.background,
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(plansProvider),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.screen, Space.xl * 2),
          children: [
            Text(S.plan, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: Space.lg),
            plans.when(
              loading: () => const LoadingState(),
              error: (e, _) => ErrorState(message: S.errorGeneric, hint: '$e', onRetry: () => ref.invalidate(plansProvider)),
              data: (list) => list.isEmpty
                  ? EmptyState(
                      icon: Icons.map_outlined,
                      title: S.emptyPlan,
                      body: S.emptyPlanHint,
                      action: Column(children: [
                        FilledButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const ImportScreen()),
                          ),
                          icon: const Icon(Icons.paste),
                          label: const Text(S.importPlan),
                        ),
                        const SizedBox(height: Space.sm),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const ManualPlanScreen()),
                          ),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text(S.manualPlan),
                        ),
                      ]),
                    )
                  : Column(children: [
                      for (final p in list) ...[
                        StrideCard(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => PlanDetailScreen(planId: p.id)),
                          ),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(p.title, style: Theme.of(context).textTheme.titleMedium),
                                const SizedBox(height: Space.xs),
                                Text(
                                  [
                                    if (p.goalTitle != null) p.goalTitle!,
                                    'v${p.versionNo}',
                                    if (p.goalStatus != null) _goalStatus(p.goalStatus!),
                                  ].join(' · '),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ]),
                            ),
                            Icon(Icons.chevron_right, color: context.c.textSecondary),
                          ]),
                        ),
                        const SizedBox(height: Space.sm),
                      ],
                    ]),
            ),
            const SizedBox(height: Space.xl),
            const SectionTitle('Qo‘shimcha'),
            _Tile(
              icon: Icons.paste,
              title: S.importPlan,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
            ),
            _Tile(
              icon: Icons.edit_outlined,
              title: S.manualPlan,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ManualPlanScreen())),
            ),
            _Tile(
              icon: Icons.menu_book_outlined,
              title: S.knowledge,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const KnowledgeScreen())),
            ),
          ],
        ),
      ),
    );
  }

  static String _goalStatus(String s) => switch (s) {
        'forming' => 'Shakllanmoqda',
        'developing' => 'Rivojlanmoqda',
        'maintaining' => 'Saqlab turilmoqda',
        'paused' => 'Pauza',
        'finished' => 'Yakunlangan',
        _ => s,
      };
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: StrideCard(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Space.minTarget),
            child: Row(children: [
              Icon(icon, color: context.c.accent),
              const SizedBox(width: Space.md),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.bodyLarge)),
              Icon(Icons.chevron_right, color: context.c.textSecondary),
            ]),
          ),
        ),
      );
}

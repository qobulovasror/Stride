import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import 'action_editor_screen.dart';
import 'versions_screen.dart';

class PlanDetailScreen extends ConsumerWidget {
  const PlanDetailScreen({super.key, required this.planId});
  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(planDetailProvider(planId));
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.plan),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: S.versions,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => VersionsScreen(planId: planId)),
            ),
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      body: async.when(
        loading: () => const LoadingState(),
        error: (e, _) => ErrorState(message: S.errorGeneric, hint: '$e', onRetry: () => ref.invalidate(planDetailProvider(planId))),
        data: (data) {
          if (data == null || data['snapshot'] == null) {
            return const EmptyState(title: S.emptyPlan, body: S.emptyPlanHint);
          }
          final snapshot = Map<String, dynamic>.from(data['snapshot'] as Map);
          final goal = data['goal'] == null ? null : Map<String, dynamic>.from(data['goal'] as Map);
          final phases = (snapshot['phases'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final actions = (snapshot['actions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final reviewDue = (data['phaseReviewDue'] as List?)?.map((e) => '$e').toSet() ?? <String>{};
          final t = Theme.of(context).textTheme;

          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl * 2),
            children: [
              if (goal != null)
                StrideCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const SectionTitle(S.activeGoal),
                    Text('${goal['title']}', style: t.titleMedium),
                    if (goal['outcome_criterion'] != null) ...[
                      const SizedBox(height: Space.sm),
                      Text('Natija mezoni: ${goal['outcome_criterion']}', style: t.bodyMedium),
                    ],
                  ]),
                ),
              const SizedBox(height: Space.lg),
              const SectionTitle(S.phases),
              if (phases.isEmpty)
                Text('Bosqich kiritilmagan.', style: t.bodyMedium)
              else
                for (final ph in phases) ...[
                  StrideCard(
                    border: reviewDue.contains(ph['stableKey']) ? context.c.warning : null,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text('${ph['title']}', style: t.titleMedium)),
                        Chip(label: Text(ph['status'] == 'confirmed' ? S.confirmedPhase : S.draftPhase)),
                      ]),
                      const SizedBox(height: Space.xs),
                      Text(
                        [
                          _horizon('${ph['horizon']}'),
                          if (ph['startsOn'] != null) '${ph['startsOn']} → ${ph['endsOn'] ?? '…'}',
                        ].join(' · '),
                        style: t.bodyMedium,
                      ),
                      if (ph['transitionCriterion'] != null) ...[
                        const SizedBox(height: Space.sm),
                        Text('O‘tish mezoni: ${ph['transitionCriterion']}', style: t.bodyMedium),
                      ],
                      if (reviewDue.contains(ph['stableKey'])) ...[
                        const SizedBox(height: Space.sm),
                        Text(S.phaseReviewDue, style: TextStyle(color: context.c.warning, fontSize: 14)),
                      ],
                    ]),
                  ),
                  const SizedBox(height: Space.sm),
                ],
              const SizedBox(height: Space.lg),
              SectionTitle(
                'Amallar (${actions.length})',
                trailing: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ActionEditorScreen(planId: planId, snapshot: snapshot),
                  )).then((_) => ref.invalidate(planDetailProvider(planId))),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(S.add),
                ),
              ),
              for (final a in actions) ...[
                StrideCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ActionEditorScreen(planId: planId, snapshot: snapshot, existing: a),
                  )).then((_) => ref.invalidate(planDetailProvider(planId))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text('${a['title']}', style: t.bodyLarge)),
                          if (a['lockedByUser'] == true)
                            Icon(Icons.lock_outline, size: 16, color: context.c.textSecondary),
                        ]),
                        const SizedBox(height: 2),
                        Text(
                          [
                            S.domainLabel('${a['domain']}'),
                            _scheduleLabel(Map<String, dynamic>.from(a['scheduleRule'] as Map)),
                            if (a['durationMin'] != null) '${a['durationMin']} daq',
                          ].join(' · '),
                          style: t.bodyMedium,
                        ),
                      ]),
                    ),
                    Icon(Icons.chevron_right, color: context.c.textSecondary),
                  ]),
                ),
                const SizedBox(height: Space.sm),
              ],
            ],
          );
        },
      ),
    );
  }

  static String _horizon(String h) => switch (h) {
        'long' => '6–12 oy yo‘nalish',
        'mid' => '1–3 oy bosqich',
        _ => 'Yaqin 1–2 hafta',
      };

  static const _days = ['', 'Du', 'Se', 'Ch', 'Pa', 'Ju', 'Sh', 'Ya'];

  static String _scheduleLabel(Map<String, dynamic> r) {
    final time = r['time'] == null ? '' : ' ${r['time']}';
    return switch (r['kind']) {
      'daily' => 'Har kuni$time',
      'weekly' => '${(r['days'] as List).map((d) => _days[d as int]).join(', ')}$time',
      'interval' => 'Har ${r['everyDays']} kunda$time',
      'once' => '${r['on']}$time',
      'date_bound' => 'Jadval bo‘yicha (${r['slot']})',
      _ => '${r['kind']}',
    };
  }
}

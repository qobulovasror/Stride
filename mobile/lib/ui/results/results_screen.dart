import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import 'weekly_review_screen.dart';

class ResultsScreen extends ConsumerWidget {
  const ResultsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);
    final planId = plans.valueOrNull?.isNotEmpty == true ? plans.valueOrNull!.first.id : null;
    final stats = ref.watch(statsProvider(planId));
    final t = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: context.c.background,
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(statsProvider(planId)),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.screen, Space.xl * 2),
          children: [
            Row(children: [
              Expanded(child: Text(S.results, style: t.headlineSmall)),
              if (planId != null)
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => WeeklyReviewScreen(planId: planId)),
                  ),
                  icon: const Icon(Icons.summarize_outlined, size: 18),
                  label: const Text(S.weeklyReview),
                ),
            ]),
            const SizedBox(height: Space.lg),
            stats.when(
              loading: () => const LoadingState(),
              error: (e, _) => ErrorState(message: S.errorGeneric, hint: '$e', onRetry: () => ref.invalidate(statsProvider(planId))),
              data: (data) => _StatsBody(data: data),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsBody extends StatelessWidget {
  const _StatsBody({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final summary = Map<String, dynamic>.from(data['summary'] as Map);
    final counts = Map<String, dynamic>.from(summary['counts'] as Map);
    final series = (data['series'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final scope = Map<String, dynamic>.from(data['dataScope'] as Map);
    final notes = (summary['notes'] as List? ?? []).map((e) => '$e').toList();
    final measurements = (data['measurements'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final sleep = (data['sleep'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    if (summary['hasData'] != true) {
      // Bo'sh tarix uchun soxta grafik chizilmaydi.
      return const EmptyState(
        icon: Icons.insights_outlined,
        title: S.noDataYet,
        body: 'Bugungi amalni bajarib qayd qilsangiz, shu yerda haqiqiy natija ko‘rinadi.',
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Ma'lumot qamrovi, birlik va davr doimo ko'rinadi.
      StrideCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${S.period}: ${scope['from']} → ${scope['to']}', style: t.labelLarge),
          const SizedBox(height: Space.xs),
          Text('${S.unit}: ${scope['unitNote']}', style: t.bodyMedium),
          const SizedBox(height: Space.sm),
          Text(
            summary['coveragePct'] == null
                ? '${S.coverage}: qayd kutiladigan sessiya yo‘q'
                : '${S.coverage}: ${summary['coveragePct']}% (${summary['recordedCount']}/${summary['expectedRecords']})',
            style: t.bodyLarge,
          ),
        ]),
      ),
      const SizedBox(height: Space.lg),
      const SectionTitle('Holatlar'),
      Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
        for (final k in const ['done', 'partial', 'skipped', 'rest', 'moved', 'no_record', 'planned'])
          if ((counts[k] as int? ?? 0) > 0) _CountChip(status: k, count: counts[k] as int),
      ]),
      const SizedBox(height: Space.lg),
      if (series.isNotEmpty) ...[
        const SectionTitle('Haftalar bo‘yicha'),
        _WeekBars(series: series),
        const SizedBox(height: Space.lg),
      ],
      if (notes.isNotEmpty) ...[
        const SectionTitle('Izohlar'),
        for (final n in notes)
          Padding(padding: const EdgeInsets.only(bottom: Space.xs), child: Text('• $n', style: t.bodyMedium)),
        const SizedBox(height: Space.lg),
      ],
      if (measurements.isNotEmpty) ...[
        const SectionTitle('O‘lchovlar'),
        for (final m in measurements)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: StrideCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${m['metric']} (${m['unit']})', style: t.labelLarge),
                const SizedBox(height: Space.xs),
                Text(
                  m['trendAvailable'] == true
                      ? '${(m['points'] as List).length} ta qayd'
                      : 'Trend uchun qayd kam (${(m['points'] as List).length} ta)',
                  style: t.bodyMedium,
                ),
              ]),
            ),
          ),
        const SizedBox(height: Space.lg),
      ],
      if (sleep.isNotEmpty) ...[
        const SectionTitle('Uyqu'),
        for (final s in sleep.take(7))
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Text(
              '${s['date']}: ${(s['minutes'] as int) ~/ 60} soat ${(s['minutes'] as int) % 60} daqiqa'
              '${(s['segments'] as int) > 1 ? ' (${s['segments']} bo‘lak)' : ''}',
              style: t.bodyLarge,
            ),
          ),
      ],
    ]);
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.status, required this.count});
  final String status;
  final int count;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
        decoration: BoxDecoration(
          color: context.c.surface,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$count', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(S.statusLabel(status), style: Theme.of(context).textTheme.bodyMedium),
        ]),
      );
}

/// Oddiy ustunli grafik. Har o'lchov bitta aniq rang bilan; ustida son bor.
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.series});
  final List<Map<String, dynamic>> series;

  @override
  Widget build(BuildContext context) {
    final maxVal = series
        .map((s) => (s['done'] as int) + (s['partial'] as int) + (s['skipped'] as int) + (s['no_record'] as int))
        .fold<int>(1, (a, b) => b > a ? b : a);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final s in series)
          Padding(
            padding: const EdgeInsets.only(right: Space.md),
            child: Semantics(
              label: '${s['bucket']}: ${s['done']} bajarildi, ${s['partial']} qisman, '
                  '${s['skipped']} o‘tkazildi, ${s['no_record']} qaydsiz',
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${s['done']}', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: Space.xs),
                SizedBox(
                  width: 44,
                  height: 120,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    _bar(context, s['no_record'] as int, maxVal, context.c.outline),
                    _bar(context, s['skipped'] as int, maxVal, context.c.textSecondary),
                    _bar(context, s['partial'] as int, maxVal, context.c.warning),
                    _bar(context, s['done'] as int, maxVal, context.c.accent),
                  ]),
                ),
                const SizedBox(height: Space.xs),
                Text('${s['bucket']}'.substring(5), style: Theme.of(context).textTheme.bodyMedium),
              ]),
            ),
          ),
      ]),
    );
  }

  static Widget _bar(BuildContext context, int value, int maxVal, Color color) {
    if (value == 0) return const SizedBox.shrink();
    return Container(
      width: 44,
      height: (value / maxVal) * 110,
      margin: const EdgeInsets.only(top: 2),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import 'weekly_review_screen.dart';

/// Bir nechta faol reja bo'lsa, foydalanuvchi qaysi birini ko'rishini tanlaydi.
final resultsPlanProvider = StateProvider<String?>((_) => null);

class ResultsScreen extends ConsumerWidget {
  const ResultsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);
    final list = plans.valueOrNull ?? const [];
    final chosen = ref.watch(resultsPlanProvider);
    final planId = list.any((p) => p.id == chosen) ? chosen : (list.isNotEmpty ? list.first.id : null);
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
            if (list.length > 1) ...[
              const SizedBox(height: Space.sm),
              DropdownButton<String>(
                value: planId,
                isExpanded: true,
                items: [for (final p in list) DropdownMenuItem(value: p.id, child: Text(p.goalTitle ?? p.title))],
                onChanged: (v) => ref.read(resultsPlanProvider.notifier).state = v,
              ),
            ],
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

    final goal = data['goal'] is Map ? Map<String, dynamic>.from(data['goal'] as Map) : null;
    final cons = data['consistency'] is Map ? Map<String, dynamic>.from(data['consistency'] as Map) : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Maqsad va uning mezoni — natija shunga nisbatan o'qiladi (BCT 1.6).
      if (goal != null) ...[
        StrideCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Maqsad: ${goal['title']}', style: t.titleMedium),
            if (goal['outcomeCriterion'] != null) ...[
              const SizedBox(height: Space.xs),
              Text('Natija mezoni: ${goal['outcomeCriterion']}', style: t.bodyMedium),
            ],
          ]),
        ),
        const SizedBox(height: Space.lg),
      ],
      if (cons != null) ...[
        _ConsistencyCard(data: cons),
        const SizedBox(height: Space.lg),
      ],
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
        const SizedBox(height: Space.sm),
        const _Legend(),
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
                      ? measurementSummary(m)
                      : 'Trend uchun qayd kam (${(m['points'] as List).length} ta)',
                  style: t.bodyMedium,
                ),
                if (m['trendAvailable'] == true) ...[
                  const SizedBox(height: Space.sm),
                  _Sparkline(values: [
                    for (final p in (m['points'] as List))
                      if ((p as Map)['value'] is num) (p['value'] as num).toDouble(),
                  ],
                      label: measurementSummary(m)),
                ],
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

/// Izchillik: "oxirgi 7 / 28 kunda N tadan M tasi" — ketma-ketlik emas, bitta o'tkazish nolga tushirmaydi.
class _ConsistencyCard extends StatelessWidget {
  const _ConsistencyCard({required this.data});
  final Map<String, dynamic> data;

  static String _line(Map w) => w['expected'] == 0
      ? 'qayd kutilgan sessiya yo‘q'
      : '${w['expected']} tadan ${w['completed']} tasi (${w['pct']}%)';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final by = (data['byAction'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return StrideCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Izchillik', style: t.titleMedium),
        const SizedBox(height: Space.xs),
        Text('Oxirgi 7 kun: ${_line(data['last7'] as Map)}', style: t.bodyLarge),
        Text('Oxirgi 28 kun: ${_line(data['last28'] as Map)}', style: t.bodyLarge),
        const SizedBox(height: Space.xs),
        Text('Odat bir necha oyda shakllanadi; bitta o‘tkazib yuborish natijani buzmaydi.', style: t.bodyMedium),
        if (by.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          for (final a in by.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(children: [
                Expanded(child: Text('${a['title']}', style: t.bodyLarge)),
                Text(
                  (a['last28'] as Map)['expected'] == 0 ? '—' : '${(a['last28'] as Map)['completed']}/${(a['last28'] as Map)['expected']}',
                  style: t.labelLarge,
                ),
              ]),
            ),
        ],
      ]),
    );
  }
}

/// "Birinchi 72 → oxirgi 70.5 kg (−1.5)" — grafikni o'qiy olmaydiganlar uchun ham tushunarli.
String measurementSummary(Map m) {
  final pts = [
    for (final p in (m['points'] as List))
      if ((p as Map)['value'] is num) (p['value'] as num).toDouble(),
  ];
  if (pts.isEmpty) return 'Qayd yo‘q';
  String f(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  final d = pts.last - pts.first;
  return '${pts.length} ta qayd · birinchi ${f(pts.first)} → oxirgi ${f(pts.last)} ${m['unit']} '
      '(${d > 0 ? '+' : d < 0 ? '−' : '±'}${f(d.abs())})';
}

/// Oddiy trend chizig'i: o'q va raqamlar matnda, grafik faqat shaklni ko'rsatadi.
class _Sparkline extends StatelessWidget {
  const _Sparkline({required this.values, required this.label});
  final List<double> values;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        excludeSemantics: true,
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: CustomPaint(painter: _SparkPainter(values, context.c.accent, context.c.outline)),
        ),
      );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color, this.base);
  final List<double> values;
  final Color color, base;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce((a, b) => a < b ? a : b), hi = values.reduce((a, b) => a > b ? a : b);
    final span = (hi - lo).abs() < 1e-9 ? 1.0 : hi - lo;
    Offset at(int i) => Offset(
          size.width * i / (values.length - 1),
          size.height - 4 - (values[i] - lo) / span * (size.height - 8),
        );
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), Paint()..color = base);
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(path, Paint()..color = color..strokeWidth = 2..style = PaintingStyle.stroke);
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(at(i), 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => !listEquals(old.values, values) || old.color != color;
}

/// WCAG 1.4.1: ustun ranglari ma'nosi matn bilan ham yozilgan.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget item(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: Space.xs),
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ]);
    return Wrap(spacing: Space.md, runSpacing: Space.xs, children: [
      item(context.c.accent, S.statusLabel('done')),
      item(context.c.warning, S.statusLabel('partial')),
      item(context.c.textSecondary, S.statusLabel('skipped')),
      item(context.c.outline, S.statusLabel('no_record')),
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

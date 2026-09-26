import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../data/api_client.dart';
import '../../domain/models.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Server qabul qilmagan qaydlar. Ular yo'qolmaydi: bu yerda mazmuni, sababi
/// va tuzatish yo'llari (boshqa sessiyaga bog'lash, qayta yuborish, o'chirish) bor.
class FailedRecordsSheet extends ConsumerStatefulWidget {
  const FailedRecordsSheet({super.key, required this.date});
  final String date;

  @override
  ConsumerState<FailedRecordsSheet> createState() => _FailedRecordsSheetState();
}

class _FailedRecordsSheetState extends ConsumerState<FailedRecordsSheet> {
  late Future<List<FailedRecord>> _future = ref.read(repositoryProvider).failedRecords();
  bool _busy = false;

  void _reload() => setState(() { _future = ref.read(repositoryProvider).failedRecords(); });

  Future<void> _run(Future<void> Function() body) async {
    setState(() => _busy = true);
    try {
      await body();
      ref.invalidate(syncStatusProvider);
      ref.invalidate(todayOccurrencesProvider(widget.date));
      ref.invalidate(statsProvider);
      _reload();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Qaydni bugungi boshqa sessiyaga bog'lash — sessiya rejadan olib tashlangan bo'lsa.
  Future<void> _relink(FailedRecord rec) async {
    final occurrences = ref.read(todayOccurrencesProvider(widget.date)).valueOrNull ?? const [];
    if (occurrences.isEmpty) return;
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text(S.failedRelink),
        children: [
          for (final o in occurrences)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: Text('${o.scheduledTime ?? ''} · ${o.title}'),
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    await _run(() => ref.read(repositoryProvider).retryFailed(rec.id, occurrenceId: chosen));
  }

  static String _kindLabel(String kind) => switch (kind) {
        'completion' => 'Bajarish qaydi',
        'measurement' => 'O‘lchov',
        'sleep' => 'Uyqu qaydi',
        _ => kind,
      };

  static String _summary(FailedRecord r) {
    final p = r.payload;
    return switch (r.kind) {
      'completion' => '${S.statusLabel('${p['status']}')}'
          '${p['difficulty'] != null ? ' · qiyinlik ${p['difficulty']}' : ''}'
          '${p['note'] != null ? ' · ${p['note']}' : ''}',
      'measurement' => '${p['metric']}: ${p['value']} ${p['unit']}',
      'sleep' => '${p['startAt']} → ${p['endAt']}',
      _ => p.toString(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.screen, Space.xl),
      child: FutureBuilder<List<FailedRecord>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingState();
          final list = snap.data ?? const <FailedRecord>[];
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.check_circle_outline,
              title: 'Qabul qilinmagan qayd yo‘q',
            );
          }
          return SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(S.failedTitle, style: t.titleMedium),
              const SizedBox(height: Space.xs),
              Text(S.failedHint, style: t.bodyMedium),
              const SizedBox(height: Space.lg),
              for (final r in list) ...[
                StrideCard(
                  border: context.c.warning,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_kindLabel(r.kind)} · ${DateFormat('d MMMM, HH:mm', 'uz').format(r.failedAt)}',
                        style: t.labelLarge),
                    const SizedBox(height: Space.xs),
                    Text(_summary(r), style: t.bodyLarge),
                    const SizedBox(height: Space.xs),
                    Text('Sabab: ${r.reason}', style: t.bodyMedium),
                    const SizedBox(height: Space.md),
                    Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                      OutlinedButton(
                        onPressed: _busy ? null : () => _run(() => ref.read(repositoryProvider).retryFailed(r.id)),
                        child: const Text(S.failedRetry),
                      ),
                      if (r.kind == 'completion')
                        OutlinedButton(
                          onPressed: _busy ? null : () => _relink(r),
                          child: const Text(S.failedRelink),
                        ),
                      TextButton(
                        onPressed: _busy ? null : () => _run(() => ref.read(repositoryProvider).discardFailed(r.id)),
                        child: const Text(S.failedDiscard),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: Space.sm),
              ],
            ]),
          );
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../state/reminder_service.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// "Bugunni moslash". Doira aniq: faqat bugun. Kelajakdagi kunlarga ko'chmaydi.
/// Bo'sh vaqt avtomatik yangi topshiriqlar bilan to'ldirilmaydi.
class AdjustTodaySheet extends ConsumerStatefulWidget {
  const AdjustTodaySheet({super.key, required this.date});
  final String date;

  @override
  ConsumerState<AdjustTodaySheet> createState() => _AdjustTodaySheetState();
}

class _AdjustTodaySheetState extends ConsumerState<AdjustTodaySheet> {
  String? _busy;
  String? _error;

  Future<void> _run(String key, Future<void> Function() body) async {
    setState(() {
      _busy = key;
      _error = null;
    });
    try {
      await body();
      ref.invalidate(todayOccurrencesProvider(widget.date));
      ref.invalidate(statsProvider);
      ref.invalidate(syncStatusProvider);
      await ref.read(reminderSyncProvider)();
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.isOffline ? '${S.offline}. ${S.offlineHint}' : e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(repositoryProvider);
    final items = ref.watch(todayOccurrencesProvider(widget.date)).valueOrNull ?? const [];
    final flexible = items.where((o) => o.status == 'planned' && !o.lockedByUser).toList();
    final fixed = items.where((o) => o.lockedByUser).toList();
    final t = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.screen, Space.lg, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
      ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(S.adjustToday, style: t.titleMedium),
          const SizedBox(height: Space.xs),
          Text('Bu o‘zgarish faqat bugunga tegishli.', style: t.bodyMedium),
          const SizedBox(height: Space.lg),

          _Option(
            icon: Icons.bolt_outlined,
            title: S.noTimeToday,
            subtitle: flexible.any((o) => o.minimalVariant != null)
                ? 'Yengilroq variant bor amallar shunga o‘tadi.'
                : 'Yengilroq variant ko‘rsatilmagan amallar o‘zgarmaydi.',
            busy: _busy == 'short',
            onTap: () => _run('short', () async {
              for (final o in flexible.where((x) => x.minimalVariant != null)) {
                await repo.recordCompletion(
                  occurrenceId: o.id, status: 'partial',
                  actualPayload: {'variant': 'minimal', 'text': o.minimalVariant},
                  note: 'Vaqt kam: yengilroq variant',
                );
              }
            }),
          ),
          _Option(
            icon: Icons.nightlight_outlined,
            title: S.restToday,
            subtitle: 'Bugungi amallar rejalangan dam sifatida belgilanadi; bajarish majburiyatiga qo‘shilmaydi.',
            busy: _busy == 'rest',
            onTap: () => _run('rest', () async {
              for (final o in flexible) {
                await repo.markRest(o.id);
              }
            }),
          ),
          _Option(
            icon: Icons.restart_alt,
            title: S.backFromBreak,
            subtitle: 'Bugungi amallar ertaga ko‘chiriladi. Eski vazifalar qarz ro‘yxatiga yig‘ilmaydi.',
            busy: _busy == 'return',
            onTap: () => _run('return', () async {
              final tomorrow = isoOf(DateTime.parse(widget.date).add(const Duration(days: 1)));
              for (final o in flexible) {
                await repo.moveOccurrence(o.id, tomorrow);
              }
            }),
          ),

          if (fixed.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: context.c.softAccent,
                borderRadius: BorderRadius.circular(Space.radiusSmall),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.lock_outline, size: 18, color: context.c.text),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'Qat’iy deb belgilangan ${fixed.length} ta amal o‘zgarmaydi: '
                    '${fixed.map((o) => o.title).join(', ')}',
                    style: t.bodyMedium,
                  ),
                ),
              ]),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            Text(_error!, style: TextStyle(color: context.c.danger)),
          ],
        ]),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.icon, required this.title, required this.subtitle, required this.onTap, this.busy = false});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
          child: Container(
            constraints: const BoxConstraints(minHeight: Space.minTarget + 8),
            padding: const EdgeInsets.all(Space.md),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(icon, color: context.c.accent),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
                ]),
              ),
            ]),
          ),
        ),
      );
}

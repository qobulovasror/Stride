import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// Zid qaydlar jim bosilmaydi: ikkalasi ham ko'rsatiladi, foydalanuvchi tanlaydi.
class ConflictSheet extends ConsumerWidget {
  const ConflictSheet({super.key, required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.screen, Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(S.conflictRecords, style: t.titleMedium),
        const SizedBox(height: Space.xs),
        Text('${occurrence.title} uchun bir nechta qayd keldi. ${S.chooseRecord}', style: t.bodyMedium),
        const SizedBox(height: Space.lg),
        for (final e in occurrence.events)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: InkWell(
              onTap: e['id'] == null
                  ? null
                  : () async {
                      await ref.read(repositoryProvider).resolveConflict(occurrence.id, e['id'] as String);
                      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
                      ref.invalidate(statsProvider);
                      if (context.mounted) Navigator.of(context).pop();
                    },
              borderRadius: BorderRadius.circular(Space.radiusSmall),
              child: Container(
                constraints: const BoxConstraints(minHeight: Space.minTarget),
                padding: const EdgeInsets.all(Space.md),
                decoration: BoxDecoration(
                  border: Border.all(color: context.c.outline),
                  borderRadius: BorderRadius.circular(Space.radiusSmall),
                ),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(S.statusLabel('${e['status']}'), style: t.labelLarge),
                      Text('${e['recordedAt'] ?? ''}'.replaceFirst('T', ' ').split('.').first, style: t.bodyMedium),
                      if (e['note'] != null) Text('${e['note']}', style: t.bodyMedium),
                    ]),
                  ),
                  Icon(Icons.check, color: context.c.accent),
                ]),
              ),
            ),
          ),
        const SizedBox(height: Space.sm),
        Text('Tanlanmagan qayd tarixda saqlanadi.', style: t.bodyMedium),
      ]),
    );
  }
}

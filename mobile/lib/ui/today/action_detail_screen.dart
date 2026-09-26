import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../domain/models.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import 'correct_record_sheet.dart';
import 'session_screen.dart';

/// Amal tafsiloti: Qanday · Nega · Manba uch qatlami.
/// Manba sahifasini ochish joriy sessiyani yo'qotmaydi (sessiya alohida ekranda).
class ActionDetailScreen extends ConsumerStatefulWidget {
  const ActionDetailScreen({super.key, required this.occurrence, this.autoStart = false});
  final ActionOccurrence occurrence;
  final bool autoStart;

  @override
  ConsumerState<ActionDetailScreen> createState() => _ActionDetailScreenState();
}

class _ActionDetailScreenState extends ConsumerState<ActionDetailScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openSession());
    }
  }

  void _openSession() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SessionScreen(occurrence: widget.occurrence)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.occurrence;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: Text(o.title, overflow: TextOverflow.ellipsis),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
          children: [
            StrideCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                  StatusChip(status: o.status),
                  if (o.lockedByUser)
                    Chip(
                      avatar: const Icon(Icons.lock_outline, size: 16),
                      label: const Text('O‘zgartirilmasin'),
                    ),
                  if (o.movedCount > 0) Chip(label: Text('${S.moved}: ${o.movedCount}')),
                ]),
                const SizedBox(height: Space.md),
                Text(
                  [
                    if (o.scheduledTime != null) o.scheduledTime!,
                    if (o.durationMin != null) '${o.durationMin} daqiqa',
                    S.domainLabel(o.domain),
                  ].join(' · '),
                  style: t.bodyMedium,
                ),
                if (o.purpose != null) ...[
                  const SizedBox(height: Space.md),
                  Text(o.purpose!, style: t.bodyLarge),
                ],
              ]),
            ),
            const SizedBox(height: Space.md),

            // ---------------------------------------------------- Qanday
            StrideCard(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
              child: DisclosureTile(
                title: S.howLabel,
                icon: Icons.list_alt_outlined,
                initiallyOpen: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (o.howSteps.isEmpty)
                    Text('Qadamlar kiritilmagan.', style: t.bodyMedium)
                  else
                    for (var i = 0; i < o.howSteps.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.sm),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${i + 1}. ', style: t.bodyLarge),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${o.howSteps[i]['text']}', style: t.bodyLarge),
                              if (o.howSteps[i]['quantity'] != null)
                                Text('${S.plannedAmount}: ${o.howSteps[i]['quantity']}', style: t.bodyMedium),
                            ]),
                          ),
                        ]),
                      ),
                  if (o.equipment != null) ...[
                    const SizedBox(height: Space.sm),
                    Text('${S.equipment}: ${o.equipment}', style: t.bodyMedium),
                  ],
                  if (o.minimalVariant != null) ...[
                    const SizedBox(height: Space.md),
                    _InfoBox(label: S.minimalVariant, text: o.minimalVariant!),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: Space.sm),

            // ------------------------------------------------------- Nega
            StrideCard(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
              child: DisclosureTile(
                title: S.whyLabel,
                icon: Icons.help_outline,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.whyForYou ?? 'Sabab kiritilmagan.', style: t.bodyLarge),
                  const SizedBox(height: Space.sm),
                  ProvenanceBadge(kind: o.whyIsAiGuess ? 'ai_guess' : 'from_text'),
                ]),
              ),
            ),
            const SizedBox(height: Space.sm),

            // ----------------------------------------------------- Manba
            StrideCard(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
              child: DisclosureTile(
                title: S.sourceLabel,
                icon: Icons.link_outlined,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _OriginSection(originId: o.originId, actionKey: o.actionStableKey),
                  const SizedBox(height: Space.md),
                  _EvidenceSection(occurrenceId: o.id),
                ]),
              ),
            ),

            const SizedBox(height: Space.xl),
            if (o.status == 'planned')
              FilledButton(onPressed: _openSession, child: const Text(S.start))
            else
              OutlinedButton.icon(
                // Qayd bor bo'lsa — alohida, ogohlantirishli tuzatish (yangi sessiya ochib ikkinchi qayd emas).
                onPressed: o.isRecorded
                    ? () async {
                        final ok = await showModalBottomSheet<bool>(
                          context: context, isScrollControlled: true, useSafeArea: true,
                          builder: (_) => CorrectRecordSheet(occurrence: o),
                        );
                        if (ok == true && context.mounted) Navigator.of(context).pop();
                      }
                    : _openSession,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Qaydni tuzatish'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Space.primaryButton)),
              ),
          ],
        ),
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.label, required this.text});
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: Space.xs),
          Text(text, style: Theme.of(context).textTheme.bodyLarge),
        ]),
      );
}

/// Dalil kuchi ochiq ko'rsatiladi: manbali da'vo, rejalash qarori va tasdiqlanmagan fikr farqlanadi.
class _EvidenceSection extends ConsumerStatefulWidget {
  const _EvidenceSection({required this.occurrenceId});
  final String occurrenceId;

  @override
  ConsumerState<_EvidenceSection> createState() => _EvidenceSectionState();
}

class _EvidenceSectionState extends ConsumerState<_EvidenceSection> {
  // Bir marta so'raladi: har qayta chizishda yangi tarmoq so'rovi bo'lmasin.
  late final Future<List<Map<String, dynamic>>> _future = ref.read(repositoryProvider).evidence(widget.occurrenceId);

  static (String, IconData) _strength(String s) => switch (s) {
        'source_backed' => ('Manba bilan tasdiqlangan', Icons.verified_outlined),
        'planning_decision' => ('Rejalash qarori (manba emas)', Icons.edit_note_outlined),
        _ => ('Tasdiqlanmagan', Icons.help_outline),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        final claims = snap.data ?? const [];
        if (snap.connectionState != ConnectionState.done || claims.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Dalillar', style: t.labelLarge),
          const SizedBox(height: Space.xs),
          for (final c in claims)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(_strength('${c['strength']}').$2, size: 18, color: context.c.textSecondary),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${c['claim_text']}', style: t.bodyLarge),
                    Text(
                      [
                        _strength('${c['strength']}').$1,
                        if (c['source_title'] != null) '${c['source_title']}',
                        if (c['source_status'] == 'outdated') 'manba eskirgan',
                        if (c['checked_on'] != null) 'tekshirilgan: ${'${c['checked_on']}'.substring(0, 10)}',
                      ].join(' · '),
                      style: t.bodyMedium,
                    ),
                  ]),
                ),
              ]),
            ),
        ]);
      },
    );
  }
}

class _OriginSection extends ConsumerWidget {
  const _OriginSection({required this.originId, required this.actionKey});
  final String? originId;
  final String actionKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    if (originId == null) {
      return Text('Kelib chiqishi qayd etilmagan.', style: t.bodyMedium);
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: ref.read(repositoryProvider).origin(originId!),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(padding: EdgeInsets.all(Space.md), child: LinearProgressIndicator());
        }
        if (snap.hasError) {
          final e = snap.error;
          // Internet yo'q bo'lsa saqlangan mazmun ko'rsatiladi, tashqi sahifa uchun tarmoq kerakligi aytiladi.
          return Text(
            e is ApiException && e.isOffline
                ? 'Internet yo‘q. Tashqi manbani ochish uchun tarmoq kerak.'
                : S.errorGeneric,
            style: t.bodyMedium,
          );
        }
        final o = snap.data!;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${o['label']}', style: t.labelLarge),
          if (o['occurredOn'] != null)
            Text('${o['occurredOn']}'.substring(0, 10), style: t.bodyMedium),
          if (o['excerpt'] != null) ...[
            const SizedBox(height: Space.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: context.c.softAccent,
                borderRadius: BorderRadius.circular(Space.radiusSmall),
              ),
              child: Text(
                '${o['excerpt']}'.length > 400 ? '${'${o['excerpt']}'.substring(0, 400)}…' : '${o['excerpt']}',
                style: t.bodyMedium,
              ),
            ),
          ],
          const SizedBox(height: Space.sm),
          Text(
            'Havola borligi tavsiyani ilmiy tasdiqlangan qilmaydi.',
            style: t.bodyMedium,
          ),
        ]);
      },
    );
  }
}

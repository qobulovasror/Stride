import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import '../../data/api_client.dart';
import '../ai/proposal_screen.dart';

/// Haftalik sharh. Raqamlar ilova hisobidan; AI faqat matn yozadi.
/// AI ishlamasa ham statistika ko'rinadi.
class WeeklyReviewScreen extends ConsumerStatefulWidget {
  const WeeklyReviewScreen({super.key, required this.planId});
  final String planId;

  @override
  ConsumerState<WeeklyReviewScreen> createState() => _WeeklyReviewScreenState();
}

class _WeeklyReviewScreenState extends ConsumerState<WeeklyReviewScreen> {
  late Future<Map<String, dynamic>> _future = ref.read(repositoryProvider).weeklyReview(widget.planId);
  bool _asking = false;

  /// Amershi G3/G4: sharhdan keyin to'g'ri vaqtda taklif so'rash imkoni. AI o'zi rejani o'zgartirmaydi —
  /// natija taklif sifatida ko'rib chiqiladi, "o'zgartirish kerak emas" ham to'liq javob.
  Future<void> _askAdjust() async {
    setState(() => _asking = true);
    try {
      final res = await ref.read(repositoryProvider).chat(
            'Haftalik natijalarim asosida rejamni moslashni taklif qil. O‘zgartirish kerak bo‘lmasa, shuni ayt.',
            planId: widget.planId,
          );
      if (!mounted) return;
      // Javob keldi — indikator to'xtaydi (oyna ochiq turganda aylanib turmasin).
      setState(() => _asking = false);
      final proposal = res['proposal'] as Map?;
      if (proposal != null) {
        ref.invalidate(pendingProposalsProvider);
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProposalScreen(proposalId: '${proposal['id']}')));
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('AI javobi'),
            content: Text([
              '${res['reply'] ?? ''}',
              if (res['proposalError'] != null) '${res['proposalError']}',
              if (res['safety'] is Map) '${(res['safety'] as Map)['message']}',
              // Ruxsat berilmagan qismlar javobga kirmagan — foydalanuvchi buni bilishi kerak.
              if ((res['withheldFromAi'] as List?)?.isNotEmpty ?? false)
                '${S.aiWithheldTitle}: ${(res['withheldFromAi'] as List).join(', ')}.',
            ].where((x) => x.isNotEmpty).join('\n\n')),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(S.close))],
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.isAiUnavailable ? S.aiUnavailable : e.message)));
      }
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.weeklyReview),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingState();
          if (snap.hasError) {
            return ErrorState(
              message: S.errorGeneric, hint: '${snap.error}',
              onRetry: () => setState(() { _future = ref.read(repositoryProvider).weeklyReview(widget.planId); }),
            );
          }
          final d = snap.data!;
          final stats = Map<String, dynamic>.from(d['stats'] as Map);
          final counts = Map<String, dynamic>.from(stats['counts'] as Map);
          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              StrideCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d['from']} → ${d['to']}', style: t.labelLarge),
                  const SizedBox(height: Space.sm),
                  Text(
                    'Rejalangan: ${stats['total']} · ${S.done}: ${counts['done']} · '
                    '${S.partial}: ${counts['partial']} · ${S.noRecord}: ${counts['no_record']}',
                    style: t.bodyLarge,
                  ),
                ]),
              ),
              const SizedBox(height: Space.lg),
              if (d['aiAvailable'] == true) ...[
                const SectionTitle('Sharh'),
                Text('${d['narrative']}', style: t.bodyLarge),
                const SizedBox(height: Space.sm),
                Text('Matnni AI yozdi; raqamlar ilova hisobidan.', style: t.bodyMedium),
              ] else
                StrideCard(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.info_outline, color: context.c.textSecondary),
                    const SizedBox(width: Space.md),
                    Expanded(child: Text('AI hozir matn yozmadi. Statistika yuqorida.', style: t.bodyLarge)),
                  ]),
                ),
              if (d['aiAvailable'] == true) ...[
                const SizedBox(height: Space.lg),
                OutlinedButton.icon(
                  onPressed: _asking ? null : _askAdjust,
                  icon: _asking
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: const Text('Rejani moslash kerakmi? AI dan so‘rash'),
                ),
                const SizedBox(height: Space.xs),
                Text('Taklif bo‘lsa, avval ko‘rib chiqasiz — o‘zingiz qabul qilmaguncha reja o‘zgarmaydi.', style: t.bodyMedium),
              ],
              const SizedBox(height: Space.lg),
              Text(
                'Agar qayd kam bo‘lsa, xulosa cheklanadi. "O‘zgartirish kerak emas" ham to‘liq natija.',
                style: t.bodyMedium,
              ),
            ],
          );
        },
      ),
    );
  }
}

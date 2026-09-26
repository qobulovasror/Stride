import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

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

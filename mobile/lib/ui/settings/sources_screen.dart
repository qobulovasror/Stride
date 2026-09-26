import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// B2: manbalar va ularning holati. Manba eskirsa, unga tayangan amallar ko'rsatiladi —
/// ilova ularni avtomatik almashtirmaydi, qaror foydalanuvchida.
class SourcesScreen extends ConsumerStatefulWidget {
  const SourcesScreen({super.key});

  @override
  ConsumerState<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends ConsumerState<SourcesScreen> {
  late Future<List<Map<String, dynamic>>> _future = ref.read(repositoryProvider).sources();

  static const statuses = {'active': 'Amalda', 'unverified': 'Tekshirilmagan', 'outdated': 'Eskirgan'};

  Future<void> _setStatus(Map<String, dynamic> s, String status) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    try {
      await ref.read(repositoryProvider).patchSource('${s['id']}', {'status': status, 'checkedOn': today});
      if (!mounted) return;
      setState(() { _future = ref.read(repositoryProvider).sources(); });
      if (status == 'outdated') await _showAffected(s);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _showAffected(Map<String, dynamic> s) async {
    final list = await ref.read(repositoryProvider).sourceAffected('${s['id']}');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bu manbaga tayangan amallar'),
        content: Text(list.isEmpty
            ? 'Joriy rejalarda bu manbaga bog‘langan amal yo‘q.'
            : '${list.map((a) => '• ${a['title']} (${a['plan_title']})').join('\n')}\n\n'
                'Ular avtomatik o‘zgartirilmaydi. Kerak bo‘lsa, amalni tahrirlang yoki AI dan taklif so‘rang.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(S.close))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(title: const Text('Manbalar'), backgroundColor: context.c.background),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingState();
          if (snap.hasError) {
            return ErrorState(message: S.errorGeneric, hint: '${snap.error}',
                onRetry: () => setState(() { _future = ref.read(repositoryProvider).sources(); }));
          }
          final list = snap.data!;
          if (list.isEmpty) {
            return const EmptyState(icon: Icons.menu_book_outlined, title: 'Manba yo‘q',
                body: 'Import qilingan reja manbalar bilan kelsa, shu yerda ko‘rinadi.');
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              for (final s in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: StrideCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${s['title']}', style: t.titleMedium),
                      if (s['url'] != null) Text('${s['url']}', style: t.bodyMedium),
                      const SizedBox(height: Space.xs),
                      Text(
                        [
                          '${s['claim_count'] ?? 0} ta da’vo',
                          if (s['checked_on'] != null) 'tekshirilgan: ${'${s['checked_on']}'.substring(0, 10)}',
                        ].join(' · '),
                        style: t.bodyMedium,
                      ),
                      const SizedBox(height: Space.sm),
                      Wrap(spacing: Space.sm, children: [
                        for (final e in statuses.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: s['status'] == e.key,
                            onSelected: s['status'] == e.key ? null : (_) => _setStatus(s, e.key),
                          ),
                      ]),
                      TextButton(onPressed: () => _showAffected(s), child: const Text('Qaysi amallar tayanadi?')),
                    ]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

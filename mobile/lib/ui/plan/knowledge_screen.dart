import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Bilim kartalari — vazifaga aylanmagan, lekin foydali mazmun.
/// Alohida pastki bo'lim emas: Reja ichidagi qidiruvdan ochiladi.
class KnowledgeScreen extends ConsumerStatefulWidget {
  const KnowledgeScreen({super.key, this.actionKey});
  final String? actionKey;

  @override
  ConsumerState<KnowledgeScreen> createState() => _KnowledgeScreenState();
}

class _KnowledgeScreenState extends ConsumerState<KnowledgeScreen> {
  final _q = TextEditingController();
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() =>
      ref.read(repositoryProvider).knowledge(query: _q.text.trim(), actionKey: widget.actionKey);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.knowledge),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.md),
            child: TextField(
              controller: _q,
              decoration: InputDecoration(
                hintText: S.search,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onSubmitted: (_) => setState(() { _future = _load(); }),
            ),
          ),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) return const LoadingState();
                if (snap.hasError) {
                  return ErrorState(
                    message: S.errorGeneric, hint: '${snap.error}',
                    onRetry: () => setState(() { _future = _load(); }),
                  );
                }
                final cards = (snap.data!['cards'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
                if (cards.isEmpty) {
                  return const EmptyState(
                    icon: Icons.menu_book_outlined,
                    title: 'Bilim kartasi yo‘q',
                    body: 'Import qilingan matndagi foydali paragraflar shu yerda saqlanadi.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
                  itemCount: cards.length,
                  separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
                  itemBuilder: (context, i) {
                    final k = cards[i];
                    final keys = (k['action_keys'] as List?)?.map((e) => '$e').toList() ?? const [];
                    return StrideCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${k['title']}', style: t.titleMedium),
                        const SizedBox(height: Space.sm),
                        Text('${k['body']}', style: t.bodyLarge),
                        if (keys.isNotEmpty) ...[
                          const SizedBox(height: Space.md),
                          Wrap(spacing: Space.sm, children: [for (final key in keys) Chip(label: Text(key))]),
                        ],
                      ]),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

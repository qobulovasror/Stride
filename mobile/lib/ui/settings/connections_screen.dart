import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Ulangan AI yordamchilari. Mahsulot ichida "MCP" atamasi faqat tafsilotda.
class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen> {
  late Future<Map<String, dynamic>> _future = ref.read(repositoryProvider).connections();

  Future<void> _revoke(String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.revoke),
        content: Text('$name endi rejangizni o‘qiy olmaydi va taklif yubora olmaydi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.revoke)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(repositoryProvider).revokeConnection(id);
      setState(() { _future = ref.read(repositoryProvider).connections(); });
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static String _scopeLabel(String s) => switch (s) {
        'plan:read' => 'Rejani o‘qish',
        'progress:read' => 'Statistikani o‘qish',
        'sources:read' => 'Manbalarni o‘qish',
        'proposal:write' => 'O‘zgarish taklif qilish',
        'record:write' => 'Natija qayd qilish',
        _ => s,
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final baseUrl = ref.watch(settingsProvider).baseUrl;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.connections),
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
              onRetry: () => setState(() { _future = ref.read(repositoryProvider).connections(); }),
            );
          }
          final list = (snap.data!['connections'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              StrideCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Tashqi AI yordamchisini ulash', style: t.labelLarge),
                  const SizedBox(height: Space.sm),
                  Text(
                    'AI mijozida ushbu manzilni qo‘shing, keyin brauzerda ochilgan sahifada '
                    'kirib ruxsatlarni tanlang. Yordamchi reja o‘zgarishini faqat taklif qiladi.',
                    style: t.bodyMedium,
                  ),
                  const SizedBox(height: Space.sm),
                  SelectableText('$baseUrl/mcp', style: t.bodyLarge),
                  const SizedBox(height: Space.xs),
                  Text('Protokol: MCP (Streamable HTTP), OAuth 2.1 + PKCE', style: t.bodyMedium),
                ]),
              ),
              const SizedBox(height: Space.lg),
              if (list.isEmpty)
                const EmptyState(
                  icon: Icons.hub_outlined,
                  title: 'Hali ulangan yordamchi yo‘q',
                  body: 'Ulangandan keyin bu yerda ruxsatlar va oxirgi foydalanish vaqti ko‘rinadi.',
                )
              else
                for (final c in list) ...[
                  StrideCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${c['client_name'] ?? c['client_id']}', style: t.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text(
                        'Ulangan: ${'${c['issued_at']}'.split('T').first}'
                        '${c['last_used_at'] != null ? ' · Oxirgi: ${'${c['last_used_at']}'.split('T').first}' : ''}',
                        style: t.bodyMedium,
                      ),
                      const SizedBox(height: Space.sm),
                      Wrap(spacing: Space.sm, runSpacing: Space.xs, children: [
                        for (final s in (c['scopes'] as List)) Chip(label: Text(_scopeLabel('$s'))),
                      ]),
                      if (c['revoked_at'] == null) ...[
                        const SizedBox(height: Space.md),
                        OutlinedButton(
                          onPressed: () => _revoke('${c['id']}', '${c['client_name'] ?? c['client_id']}'),
                          child: const Text(S.revoke),
                        ),
                      ] else
                        Padding(
                          padding: const EdgeInsets.only(top: Space.sm),
                          child: Text('Bekor qilingan', style: TextStyle(color: context.c.textSecondary)),
                        ),
                    ]),
                  ),
                  const SizedBox(height: Space.sm),
                ],
            ],
          );
        },
      ),
    );
  }
}

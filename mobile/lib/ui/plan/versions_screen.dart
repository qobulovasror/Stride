import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Reja versiyalari tarixi. Ortga qaytarish YANGI versiya yaratadi;
/// bajarish qaydlari hech qachon o'chirilmaydi.
class VersionsScreen extends ConsumerStatefulWidget {
  const VersionsScreen({super.key, required this.planId});
  final String planId;

  @override
  ConsumerState<VersionsScreen> createState() => _VersionsScreenState();
}

class _VersionsScreenState extends ConsumerState<VersionsScreen> {
  late Future<Map<String, dynamic>> _future = ref.read(repositoryProvider).planVersions(widget.planId);
  bool _busy = false;

  Future<void> _rollback(String versionId, int no) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('v$no ga qaytarish'),
        content: const Text(
          'Eski mazmun bilan yangi versiya yaratiladi. Bajarish qaydlaringiz o‘chirilmaydi.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.rollback)),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).rollback(widget.planId, versionId);
      ref.invalidate(planDetailProvider(widget.planId));
      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
      setState(() { _future = ref.read(repositoryProvider).planVersions(widget.planId); });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _author(String a) => switch (a) {
        'user' => 'Siz',
        'ai_chat' => 'Ilova ichidagi AI',
        'ai_mcp' => 'Tashqi AI yordamchisi',
        'import' => 'Import',
        'rollback' => 'Qaytarish',
        _ => a,
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.versions),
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
              onRetry: () => setState(() { _future = ref.read(repositoryProvider).planVersions(widget.planId); }),
            );
          }
          final versions = (snap.data!['versions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              for (final v in versions) ...[
                StrideCard(
                  border: v['is_current'] == true ? context.c.accent : null,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text('v${v['version_no']}', style: t.titleMedium),
                      const SizedBox(width: Space.sm),
                      if (v['is_current'] == true)
                        Chip(label: const Text('Joriy'), backgroundColor: context.c.softAccent),
                    ]),
                    const SizedBox(height: Space.xs),
                    Text('${_author('${v['author']}')} · ${'${v['created_at']}'.replaceFirst('T', ' ').split('.').first}',
                        style: t.bodyMedium),
                    if (v['reason'] != null) ...[
                      const SizedBox(height: Space.sm),
                      Text('${v['reason']}', style: t.bodyLarge),
                    ],
                    if (v['effective_from'] != null)
                      Text('${S.effectiveFrom}: ${'${v['effective_from']}'.substring(0, 10)}', style: t.bodyMedium),
                    if (v['is_current'] != true) ...[
                      const SizedBox(height: Space.md),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _rollback('${v['id']}', v['version_no'] as int),
                        child: const Text(S.rollback),
                      ),
                    ],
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

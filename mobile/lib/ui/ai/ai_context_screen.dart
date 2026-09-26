import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// "AI men haqimda nimalarni biladi?" — fakt, taxmin, kelib chiqish va
/// amal qilish muddati. Har biri uchun AIga ulashish tanlovi alohida.
class AiContextScreen extends ConsumerStatefulWidget {
  const AiContextScreen({super.key});

  @override
  ConsumerState<AiContextScreen> createState() => _AiContextScreenState();
}

class _AiContextScreenState extends ConsumerState<AiContextScreen> {
  late Future<Map<String, dynamic>> _future = ref.read(repositoryProvider).aiContext();
  bool _busy = false;

  void _reload() => setState(() { _future = ref.read(repositoryProvider).aiContext(); });

  Future<void> _toggleShare(String id, bool value) async {
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).patch('/v1/ai/context/facts/$id', {'shareWithAi': value});
      _reload();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFact() async {
    final label = TextEditingController();
    final value = TextEditingController();
    var category = 'work';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Fakt qo‘shish'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: label, decoration: const InputDecoration(labelText: 'Nomi')),
            const SizedBox(height: Space.sm),
            TextField(controller: value, decoration: const InputDecoration(labelText: 'Qiymati')),
            const SizedBox(height: Space.sm),
            DropdownButtonFormField<String>(
              initialValue: category,
              decoration: const InputDecoration(labelText: 'Turi'),
              items: const [
                DropdownMenuItem(value: 'work', child: Text('Ish')),
                DropdownMenuItem(value: 'schedule', child: Text('Jadval')),
                DropdownMenuItem(value: 'equipment', child: Text('Jihoz')),
                DropdownMenuItem(value: 'preference', child: Text('Did')),
                DropdownMenuItem(value: 'temporary', child: Text('Vaqtinchalik holat')),
                DropdownMenuItem(value: 'health', child: Text('Sog‘liq')),
                DropdownMenuItem(value: 'other', child: Text('Boshqa')),
              ],
              onChanged: (v) => setLocal(() => category = v ?? 'other'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.save)),
          ],
        ),
      ),
    );
    if (ok != true || label.text.trim().isEmpty) return;
    await ref.read(apiClientProvider).post('/v1/ai/context/facts', {
      'category': category, 'label': label.text.trim(), 'value': value.text.trim(),
    });
    _reload();
  }

  static String _consentLabel(String scope) => switch (scope) {
        'profile' => 'Profil cheklovlari',
        'health_records' => 'Sog\u2018liq qaydlari (mashq, uyqu, ovqat)',
        'spiritual' => 'Ma\u2019naviy bo\u2018lim',
        'chat_excerpts' => 'Suhbat parchalari',
        _ => scope,
      };

  static String _consentHint(String scope) => switch (scope) {
        'profile' => 'Ish vaqti, jihoz va boshqa reja cheklovlari.',
        'health_records' => 'Bularsiz AI mashq va uyqu rejangiz haqida maslahat bera olmaydi.',
        'spiritual' => 'Diniy amallaringiz va ularning qaydlari.',
        'chat_excerpts' => 'Import qilingan suhbat matni.',
        _ => '',
      };

  static String _categoryLabel(String c) => switch (c) {
        'work' => 'Ish',
        'schedule' => 'Jadval',
        'equipment' => 'Jihoz',
        'preference' => 'Did',
        'temporary' => 'Vaqtinchalik',
        'health' => 'Sog‘liq',
        _ => 'Boshqa',
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.aiContext),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
        actions: [IconButton(onPressed: _busy ? null : _addFact, icon: const Icon(Icons.add), tooltip: S.add)],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingState();
          if (snap.hasError) return ErrorState(message: S.errorGeneric, hint: '${snap.error}', onRetry: _reload);
          final facts = (snap.data!['facts'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final sent = Map<String, dynamic>.from(snap.data!['sentToAi'] as Map);
          final declined = (snap.data!['declinedPatterns'] as List? ?? []).map((e) => '$e').toList();
          final consents = (snap.data!['consents'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final withheld = ((snap.data!['withheldFromAi'] as List?) ?? const []).map((e) => '$e').toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              StrideCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('AIga nima yuboriladi', style: t.labelLarge),
                  const SizedBox(height: Space.sm),
                  Text(
                    '• ${sent['factCount']} ta belgilangan fakt\n'
                    '• ${sent['hasPlan'] == true ? 'Joriy reja' : 'Reja yo‘q'}\n'
                    '• Oxirgi ${sent['statsPeriodDays']} kunlik statistika (ilova hisobidan)',
                    style: t.bodyLarge,
                  ),
                ]),
              ),
              const SizedBox(height: Space.lg),
              const SectionTitle(S.consents),
              StrideCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    withheld.isEmpty
                        ? 'Hozircha hamma ruxsat berilgan qismlar yuborilmoqda.'
                        : '${S.aiWithheldTitle}: ${withheld.join(', ')}.',
                    style: t.bodyMedium,
                  ),
                  for (final c in consents)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: c['granted'] == true,
                      title: Text(_consentLabel('${c['scope']}')),
                      subtitle: Text(_consentHint('${c['scope']}'), style: t.bodyMedium),
                      onChanged: _busy
                          ? null
                          : (v) async {
                              await ref.read(repositoryProvider).setConsent('${c['scope']}', v);
                              _reload();
                            },
                    ),
                ]),
              ),
              const SizedBox(height: Space.lg),
              SectionTitle('Faktlar (${facts.length})'),
              if (facts.isEmpty)
                Text('Hali fakt yo‘q.', style: t.bodyMedium)
              else
                for (final f in facts) ...[
                  StrideCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text('${f['label']}', style: t.labelLarge)),
                        Chip(label: Text(_categoryLabel('${f['category']}'))),
                      ]),
                      const SizedBox(height: Space.xs),
                      Text('${f['value']}', style: t.bodyLarge),
                      const SizedBox(height: Space.sm),
                      Row(children: [
                        ProvenanceBadge(kind: switch (f['confidence']) { 'user_confirmed' => 'user', 'imported' => 'from_text', _ => 'ai_guess' }),
                        if (f['origin_label'] != null) ...[
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text('· ${f['origin_label']}',
                                style: t.bodyMedium, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ]),
                      if (f['valid_to'] != null)
                        Text('Amal qiladi: ${'${f['valid_to']}'.substring(0, 10)} gacha', style: t.bodyMedium),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: f['share_with_ai'] == true,
                        onChanged: _busy ? null : (v) => _toggleShare('${f['id']}', v),
                        title: const Text(S.shareWithAi),
                      ),
                    ]),
                  ),
                  const SizedBox(height: Space.sm),
                ],
              if (declined.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                const SectionTitle(S.rejectAlways),
                Text('Bu takliflar qaytarilmaydi. Sozlamalardan bekor qilishingiz mumkin.', style: t.bodyMedium),
                const SizedBox(height: Space.sm),
                Wrap(spacing: Space.sm, children: [for (final d in declined) Chip(label: Text(d))]),
              ],
            ],
          );
        },
      ),
    );
  }
}

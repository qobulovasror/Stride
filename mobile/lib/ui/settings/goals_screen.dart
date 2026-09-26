import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// B1: bir nechta maqsad kunlik vaqtni bo'lishadi. Foydalanuvchi ustuvorlik va holatni o'zi tanlaydi,
/// kunlik sig'im belgilaydi va qaysi kunlar oshib ketayotganini ko'radi (ilova jim qisqartirmaydi).
class GoalsScreen extends ConsumerStatefulWidget {
  const GoalsScreen({super.key});

  @override
  ConsumerState<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends ConsumerState<GoalsScreen> {
  late Future<(List<Map<String, dynamic>>, Map<String, dynamic>)> _future = _load();

  Future<(List<Map<String, dynamic>>, Map<String, dynamic>)> _load() async {
    final repo = ref.read(repositoryProvider);
    return (await repo.plansRaw(), await repo.weekLoad());
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      ref.invalidate(plansProvider);
      _reload();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _editCapacity(int? current) async {
    final ctrl = TextEditingController(text: current?.toString() ?? '');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kunlik vaqt budjeti'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Daqiqa (bo‘sh — cheklovsiz)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text(S.save)),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null) return;
    final n = int.tryParse(v);
    if (v.isNotEmpty && (n == null || n < 10 || n > 1440)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('10 dan 1440 gacha daqiqa kiriting.')));
      return;
    }
    await _run(() => ref.read(repositoryProvider).setDailyCapacity(v.isEmpty ? null : n));
  }

  static const _statuses = {
    'forming': 'Shakllanmoqda', 'developing': 'Rivojlanmoqda', 'maintaining': 'Saqlanmoqda',
    'paused': 'Pauzada', 'finished': 'Yakunlangan',
  };
  static const _days = ['', 'Dushanba', 'Seshanba', 'Chorshanba', 'Payshanba', 'Juma', 'Shanba', 'Yakshanba'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(title: const Text('Maqsadlar va vaqt'), backgroundColor: context.c.background),
      body: FutureBuilder<(List<Map<String, dynamic>>, Map<String, dynamic>)>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LoadingState();
          if (snap.hasError) return ErrorState(message: S.errorGeneric, hint: '${snap.error}', onRetry: _reload);
          final (plans, load) = snap.data!;
          final cap = load['capacityMin'] as int?;
          final days = (load['days'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              StrideCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.hourglass_bottom_outlined),
                  title: const Text('Kunlik vaqt budjeti'),
                  subtitle: Text(cap == null ? 'Belgilanmagan — to‘qnashuv ogohlantirilmaydi' : '$cap daqiqa'),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: () => _editCapacity(cap),
                ),
              ),
              const SizedBox(height: Space.lg),
              const SectionTitle('Hafta kunlari bo‘yicha'),
              for (final d in days)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.xs),
                  child: Row(children: [
                    SizedBox(width: 110, child: Text(_days[d['weekday'] as int], style: t.bodyLarge)),
                    Expanded(
                      child: Text(
                        '${d['totalMin']} daq${cap == null ? '' : ' / $cap'}${d['over'] == true ? ' — oshib ketdi' : ''}',
                        style: t.bodyLarge?.copyWith(color: d['over'] == true ? context.c.danger : null),
                      ),
                    ),
                    if (d['over'] == true) Icon(Icons.warning_amber_outlined, size: 18, color: context.c.danger),
                  ]),
                ),
              if (days.any((d) => d['over'] == true))
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    'Oshib ketgan kunlarda past ustuvorlikdagi maqsadni pauzaga qo‘ying yoki amallarni '
                    'yengil variantga o‘tkazing. Ilova o‘zi hech narsani qisqartirmaydi.',
                    style: t.bodyMedium,
                  ),
                ),
              const SizedBox(height: Space.lg),
              const SectionTitle('Maqsadlar'),
              for (final p in plans.where((p) => p['goal_id'] != null))
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: StrideCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['goal_title'] ?? p['title']}', style: t.titleMedium),
                      const SizedBox(height: Space.sm),
                      Row(children: [
                        const Text('Ustuvorlik'),
                        const SizedBox(width: Space.sm),
                        DropdownButton<int>(
                          value: (p['priority'] as int?) ?? 3,
                          items: [
                            for (var i = 1; i <= 5; i++)
                              DropdownMenuItem(value: i, child: Text(i == 1 ? '1 (eng muhim)' : '$i')),
                          ],
                          onChanged: (v) => v == null ? null : _run(() => ref.read(repositoryProvider).patchGoal('${p['goal_id']}', {'priority': v})),
                        ),
                        const Spacer(),
                        DropdownButton<String>(
                          value: _statuses.containsKey(p['goal_status']) ? '${p['goal_status']}' : 'developing',
                          items: [for (final e in _statuses.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                          onChanged: (v) => v == null ? null : _run(() => ref.read(repositoryProvider).patchGoal('${p['goal_id']}', {'status': v})),
                        ),
                      ]),
                    ]),
                  ),
                ),
              if (!plans.any((p) => p['goal_id'] != null)) Text('Hali maqsad yo‘q.', style: t.bodyMedium),
            ],
          );
        },
      ),
    );
  }
}

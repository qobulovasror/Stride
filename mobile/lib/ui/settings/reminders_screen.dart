import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../notifications/reminders.dart';
import '../../state/providers.dart';
import '../../state/reminder_service.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Eslatma kanallari va jim vaqtlar. Ruxsat rad etilsa ilova ishlashda davom etadi.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  late Future<Map<String, dynamic>> _future = ref.read(repositoryProvider).reminderSettings();
  ReminderPermission _permission = Reminders.instance.permission;
  bool _asking = false;

  static String _channelLabel(String c) => switch (c) {
        'daily_action' => 'Kundalik amallar',
        'session' => 'Boshlangan sessiya',
        'weekly_review' => 'Haftalik sharh',
        _ => c,
      };

  Future<void> _ask() async {
    setState(() => _asking = true);
    final p = await Reminders.instance.requestPermission();
    if (!mounted) return;
    setState(() {
      _permission = p;
      _asking = false;
    });
    // Ruxsat berilishi bilan mavjud sessiyalar uchun signallar qo'yiladi.
    await ref.read(reminderSyncProvider)();
    if (mounted) setState(() {});
  }

  Future<void> _save(Map<String, dynamic> body) async {
    try {
      await ref.read(repositoryProvider).saveReminder(body);
      await ref.read(reminderSyncProvider)();
      if (!mounted) return;
      setState(() => _future = ref.read(repositoryProvider).reminderSettings());
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.reminders),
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
              onRetry: () => setState(() => _future = ref.read(repositoryProvider).reminderSettings()),
            );
          }
          final list = (snap.data!['reminders'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              StrideCard(
                border: _permission == ReminderPermission.granted ? null : context.c.warning,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    _permission == ReminderPermission.granted
                        ? 'Eslatmalar yoqilgan'
                        : S.permissionDenied,
                    style: t.labelLarge,
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    _permission == ReminderPermission.granted
                        ? 'Navbatdagi amal vaqtida bir marta eslatamiz. Jim vaqtlarda yubormaymiz. '
                            'Bildirishnoma daqiqasiga aniq kelishi telefon sozlamalariga bog\u2018liq.'
                        : '${S.permissionDeniedHint} Quyidagi tugma tizim so\u2018rovini ochadi; '
                            'avval rad etilgan bo\u2018lsa, tizim sozlamalaridan yoqish kerak.',
                    style: t.bodyMedium,
                  ),
                  if (_permission != ReminderPermission.granted) ...[
                    const SizedBox(height: Space.md),
                    OutlinedButton(onPressed: _asking ? null : _ask, child: const Text('Ruxsat berish')),
                  ],
                  const SizedBox(height: Space.sm),
                  FutureBuilder<List<int>>(
                    future: Reminders.instance.pendingIds(),
                    builder: (context, snap) => Text(
                      snap.hasData
                          ? 'Rejalashtirilgan signallar: ${snap.data!.length}'
                          : 'Rejalashtirilgan signallar tekshirilmoqda…',
                      style: t.bodyMedium,
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: Space.lg),
              for (final r in list) ...[
                StrideCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: r['enabled'] == true,
                      title: Text(_channelLabel('${r['channel']}')),
                      onChanged: (v) => _save({
                        'channel': r['channel'], 'enabled': v,
                        'quietFrom': r['quiet_from']?.toString().substring(0, 5),
                        'quietTo': r['quiet_to']?.toString().substring(0, 5),
                        'leadMin': r['lead_min'] ?? 10,
                      }),
                    ),
                    if (r['quiet_from'] != null)
                      Text(
                        '${S.quietHours}: ${'${r['quiet_from']}'.substring(0, 5)} – ${'${r['quiet_to']}'.substring(0, 5)}',
                        style: t.bodyMedium,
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

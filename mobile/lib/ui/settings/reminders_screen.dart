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
      setState(() { _future = ref.read(repositoryProvider).reminderSettings(); });
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// `9:00` yoki `09:00:00` — ikkalasi ham `09:00`.
  static String? _hhmm(dynamic v) {
    if (v == null) return null;
    final p = '$v'.split(':');
    return p.length < 2 ? null : '${p[0].padLeft(2, '0')}:${p[1].padLeft(2, '0')}';
  }

  Map<String, dynamic> _body(Map<String, dynamic> r) => {
        'channel': r['channel'], 'enabled': r['enabled'] == true,
        'quietFrom': _hhmm(r['quiet_from']), 'quietTo': _hhmm(r['quiet_to']),
        'leadMin': r['lead_min'] ?? 10,
      };

  Future<String?> _pickTime(String? current, String help) async {
    final parts = (current ?? '22:00').split(':');
    final t = await showTimePicker(
      context: context,
      helpText: help,
      initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
    );
    return t == null ? null : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _editQuiet(Map<String, dynamic> r) async {
    final from = await _pickTime(_hhmm(r['quiet_from']), 'Jim vaqt boshlanishi');
    if (from == null || !mounted) return;
    final to = await _pickTime(_hhmm(r['quiet_to']) ?? '07:00', 'Jim vaqt tugashi');
    if (to == null || !mounted) return;
    if (to == from) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Boshlanish va tugash bir xil bo‘lmasin.')));
      return;
    }
    await _save({..._body(r), 'quietFrom': from, 'quietTo': to});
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
              onRetry: () => setState(() { _future = ref.read(repositoryProvider).reminderSettings(); }),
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
              const SizedBox(height: Space.md),
              // Ba'zi telefonlar (Xiaomi, Samsung, Huawei) fondagi ilovani "uxlatib" signalni kechiktiradi.
              StrideCard(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.battery_alert_outlined, color: context.c.textSecondary),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      'Eslatma kechiksa yoki kelmasa: Sozlamalar → Ilovalar → Stride → Batareya → '
                      '“Cheklanmagan” ni tanlang. Ba’zi telefonlarda “Avtoishga tushirish” ni ham yoqish kerak.',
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
                      onChanged: (v) => _save({..._body(r), 'enabled': v}),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.bedtime_outlined),
                      title: const Text(S.quietHours),
                      subtitle: Text(r['quiet_from'] == null
                          ? 'Belgilanmagan'
                          : '${_hhmm(r['quiet_from'])} – ${_hhmm(r['quiet_to'])} · bu vaqtda eslatma kelmaydi'),
                      trailing: r['quiet_from'] == null
                          ? const Icon(Icons.edit_outlined, size: 18)
                          : IconButton(
                              tooltip: 'Jim vaqtni o‘chirish',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => _save({..._body(r), 'quietFrom': null, 'quietTo': null}),
                            ),
                      onTap: () => _editQuiet(r),
                    ),
                    if (r['channel'] != 'weekly_review')
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.timer_outlined),
                        title: const Text('Qancha oldin eslatish'),
                        trailing: DropdownButton<int>(
                          value: r['lead_min'] as int? ?? 10,
                          items: [
                            // Ro'yxatda yo'q joriy qiymat ham ko'rinadi (ekrandagi va saqlangan bir xil).
                            for (final m in ({0, 5, 10, 15, 30, 60, r['lead_min'] as int? ?? 10}.toList()..sort()))
                              DropdownMenuItem(value: m, child: Text(m == 0 ? 'O‘z vaqtida' : '$m daqiqa')),
                          ],
                          onChanged: (m) => m == null ? null : _save({..._body(r), 'leadMin': m}),
                        ),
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

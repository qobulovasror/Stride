import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../notifications/reminders.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../onboarding/welcome_screen.dart';
import '../widgets/common.dart';
import '../../state/clipboard_guard.dart';
import 'connections_screen.dart';
import 'goals_screen.dart';
import 'sources_screen.dart';
import 'prayer_screen.dart';
import 'reminders_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static bool _signingOut = false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.settings),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
        children: [
          const SectionTitle(S.appearance),
          StrideCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Rang', style: t.labelLarge),
              const SizedBox(height: Space.sm),
              Wrap(spacing: Space.sm, children: [
                for (final p in [
                  (StridePalette.green, S.paletteGreen),
                  (StridePalette.indigo, S.paletteIndigo),
                  (StridePalette.terracotta, S.paletteTerracotta),
                ])
                  ChoiceChip(
                    label: Text(p.$2),
                    selected: s.palette == p.$1,
                    onSelected: (_) => n.setPalette(p.$1),
                  ),
              ]),
              const SizedBox(height: Space.lg),
              Text('Mavzu', style: t.labelLarge),
              const SizedBox(height: Space.sm),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text(S.themeSystem)),
                  ButtonSegment(value: ThemeMode.light, label: Text(S.themeLight)),
                  ButtonSegment(value: ThemeMode.dark, label: Text(S.themeDark)),
                ],
                selected: {s.themeMode},
                onSelectionChanged: (v) => n.setThemeMode(v.first),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: s.reduceMotion,
                onChanged: n.setReduceMotion,
                title: const Text(S.reduceMotion),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: s.hapticsEnabled,
                onChanged: n.setHaptics,
                title: const Text(S.haptics),
              ),
            ]),
          ),
          const SizedBox(height: Space.lg),
          const SectionTitle('Ma’lumot va ulanishlar'),
          _Tile(
            icon: Icons.hub_outlined,
            title: S.connections,
            subtitle: 'Tashqi AI yordamchilariga berilgan ruxsatlar',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectionsScreen())),
          ),
          _Tile(
            icon: Icons.notifications_outlined,
            title: S.reminders,
            subtitle: S.quietHours,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RemindersScreen())),
          ),
          _Tile(
            icon: Icons.mosque_outlined,
            title: S.prayerSchedule,
            subtitle: 'Sanali jadval importi va qo‘lda tuzatish',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrayerScreen())),
          ),
          const _ConsentsSection(),
          const SizedBox(height: Space.lg),
          const SectionTitle('Hisob'),
          _Tile(
            icon: Icons.flag_outlined,
            title: 'Maqsadlar va vaqt',
            subtitle: 'Ustuvorlik, holat va kunlik vaqt budjeti',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GoalsScreen())),
          ),
          _Tile(
            icon: Icons.menu_book_outlined,
            title: 'Manbalar',
            subtitle: 'Holati va unga tayangan amallar',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SourcesScreen())),
          ),
          _Tile(
            icon: Icons.download_outlined,
            title: S.exportData,
            subtitle: 'Reja, manbalar, tarix va natijalar (JSON)',
            onTap: () => _export(context, ref),
          ),
          _Tile(
            icon: Icons.restore_outlined,
            title: 'Zaxiradan tiklash',
            subtitle: 'Eksport faylidan rejalar, qaydlar, o‘lchovlar va uyqu',
            onTap: () => _restore(context, ref),
          ),
          _Tile(
            icon: Icons.dns_outlined,
            title: S.serverAddress,
            subtitle: s.baseUrl,
            onTap: () => _editBaseUrl(context, ref),
          ),
          _Tile(
            icon: Icons.password_outlined,
            title: 'Parolni almashtirish',
            subtitle: 'Boshqa qurilmalar va AI ulanishlari yopiladi',
            onTap: () => _changePassword(context, ref),
          ),
          _Tile(
            icon: Icons.devices_other_outlined,
            title: 'Boshqa qurilmalardan chiqish',
            subtitle: 'Faqat shu telefon kirgan holda qoladi',
            onTap: () => _logoutOthers(context, ref),
          ),
          _Tile(
            icon: Icons.logout,
            title: S.signOut,
            subtitle: 'Lokal ma’lumot ham tozalanadi',
            onTap: () => _signOut(context, ref),
          ),
          _Tile(
            icon: Icons.delete_forever_outlined,
            title: S.deleteAccount,
            subtitle: 'Qaytarib bo‘lmaydi',
            danger: true,
            onTap: () => _deleteAccount(context, ref),
          ),
          const SizedBox(height: Space.lg),
          Text('Stride · ma’lumotlaringiz serverda va telefoningizda saqlanadi.',
              textAlign: TextAlign.center, style: t.bodyMedium),
        ],
      ),
    );
  }

  static Future<void> _export(BuildContext context, WidgetRef ref) async {
    // MASVS-PRIVACY: nusxa xotirasi boshqa ilovalarga ochiq — avval ogohlantiramiz, keyin tozalaymiz.
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.exportData),
        content: const Text(
          'Eksport sog‘liq qaydlari va ma’naviy amallarni o‘z ichiga oladi. U nusxa olish xotirasiga '
          'ko‘chiriladi va 60 soniyadan keyin avtomatik tozalanadi. Uni faqat ishonchli joyga qo‘ying.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ko‘chirish')),
        ],
      ),
    );
    if (go != true) return;
    try {
      final data = await ref.read(repositoryProvider).exportAll();
      final text = const JsonEncoder.withIndent('  ').convert(data);
      await Clipboard.setData(ClipboardData(text: text));
      ClipboardGuard.instance.arm(text);
      if (!context.mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(S.exportData),
          content: Text(
            'Eksport nusxa olish xotirasiga ko‘chirildi (${(text.length / 1024).toStringAsFixed(1)} KB).\n\n'
            '${data['warning']}',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(S.close))],
        ),
      );
    } on ApiException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Zaxiradan tiklash'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Eksport qilingan JSON ni joylashtiring. Qayta tiklash dublikat yaratmaydi.'),
          const SizedBox(height: Space.sm),
          TextField(controller: ctrl, maxLines: 6, decoration: const InputDecoration(labelText: 'Eksport JSON')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tiklash')),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final data = jsonDecode(text);
      if (data is! Map) throw const FormatException();
      final r = await ref.read(repositoryProvider).restore(Map<String, dynamic>.from(data));
      ref.invalidate(plansProvider);
      ref.invalidate(statsProvider);
      messenger.showSnackBar(SnackBar(content: Text(
        'Tiklandi: ${r['plans']} reja, ${r['completions']} qayd, ${r['measurements']} o‘lchov, ${r['sleepSegments']} uyqu bo‘lagi.'
        '${(r['skippedRows'] ?? 0) > 0 ? ' ${r['skippedRows']} ta buzilgan qator o‘tkazildi.' : ''}',
      )));
    } on FormatException {
      messenger.showSnackBar(const SnackBar(content: Text('JSON o‘qilmadi — Stride eksport faylini joylashtiring.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static Future<void> _editBaseUrl(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController(text: ref.read(settingsProvider).baseUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.serverAddress),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'http://10.0.2.2:8787')),
          const SizedBox(height: Space.sm),
          const Text('Emulatorda 10.0.2.2, haqiqiy telefonda kompyuteringiz IP manzili.',
              style: TextStyle(fontSize: 13)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.save)),
        ],
      ),
    );
    if (ok != true) return;
    final url = ctrl.text.trim();
    if (!isAllowedBaseUrl(url)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Manzil https bilan boshlanishi kerak.')),
        );
      }
      return;
    }
    await ref.read(settingsProvider.notifier).setBaseUrl(url);
  }

  static Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Parolni almashtirish'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: current, obscureText: true, autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Joriy parol')),
          const SizedBox(height: Space.sm),
          TextField(controller: next, obscureText: true, autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Yangi parol (kamida 8 belgi)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.save)),
        ],
      ),
    );
    final cur = current.text, nw = next.text;
    current.dispose();
    next.dispose();
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (nw.length < 8) {
      messenger.showSnackBar(const SnackBar(content: Text('Yangi parol kamida 8 belgi bo‘lsin.')));
      return;
    }
    try {
      await ref.read(apiClientProvider).post('/v1/auth/password', {'currentPassword': cur, 'newPassword': nw});
      messenger.showSnackBar(const SnackBar(content: Text('Parol almashtirildi. Boshqa sessiyalar yopildi.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static Future<void> _logoutOthers(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await ref.read(apiClientProvider).post('/v1/auth/logout-others');
      messenger.showSnackBar(SnackBar(content: Text('${r['revoked'] ?? 0} ta boshqa sessiya yopildi.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    // Chiqishdan oldin navbatni yuborishga urinamiz — yuborilmagani ogohlantirishda aniq soni bilan.
    if (_signingOut) return;
    _signingOut = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(content: Row(children: [
        CircularProgressIndicator(), SizedBox(width: Space.md), Expanded(child: Text('Qaydlar yuborilmoqda…')),
      ])),
    );
    final repo = ref.read(repositoryProvider);
    int pending;
    try {
      pending = (await repo.flush().timeout(const Duration(seconds: 12), onTimeout: repo.status)).pending;
    } catch (_) {
      pending = await ref.read(localDbProvider).outboxCount();
    } finally {
      _signingOut = false;
      if (context.mounted) Navigator.of(context).pop();
    }
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.signOut),
        content: Text(pending > 0
            ? '$pending ta qayd hali serverga yuborilmagan va chiqishda o‘chadi. Internetni tekshirib, keyinroq chiqishni tavsiya qilamiz.'
            : 'Telefondagi kesh ham tozalanadi. Barcha qaydlar serverda saqlangan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.signOut)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      // Callbacksiz mijoz: token allaqachon bekor bo'lsa "sessiya tugadi" oqimi ishga tushmasin.
      final s = ref.read(settingsProvider);
      await ApiClient(baseUrl: s.baseUrl, token: s.token).post('/v1/auth/logout');
    } on ApiException {
      // Tarmoq bo'lmasa ham lokal chiqish bajariladi.
    }
    await Reminders.instance.cancelAll();
    await ref.read(localDbProvider).wipe();
    await ref.read(settingsProvider.notifier).setToken(null);
    if (context.mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const WelcomeScreen()), (_) => false,
      );
    }
  }

  static Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.deleteAccount),
        content: const Text(
          'Hisobingiz, rejalaringiz, qaydlaringiz va manbalaringiz butunlay o‘chiriladi. '
          'Bu amalni qaytarib bo‘lmaydi. Avval eksport qilishni tavsiya qilamiz.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.delete)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(repositoryProvider).deleteAccount();
      await Reminders.instance.cancelAll();
      await ref.read(localDbProvider).wipe();
      await ref.read(settingsProvider.notifier).setToken(null);
      if (context.mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const WelcomeScreen()), (_) => false,
        );
      }
    } on ApiException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _ConsentsSection extends ConsumerStatefulWidget {
  const _ConsentsSection();

  @override
  ConsumerState<_ConsentsSection> createState() => _ConsentsSectionState();
}

class _ConsentsSectionState extends ConsumerState<_ConsentsSection> {
  late Future<Map<String, dynamic>> _future = ref.read(repositoryProvider).consents();

  static String _label(String scope) => switch (scope) {
        'profile' => 'Profil cheklovlari',
        'health_records' => 'Sog‘liq qaydlari',
        'spiritual' => 'Ma’naviy bo‘lim',
        'chat_excerpts' => 'Suhbat parchalari',
        _ => scope,
      };

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done || snap.hasError) {
            return const SizedBox.shrink();
          }
          final list = (snap.data!['consents'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: Space.lg),
            const SectionTitle(S.consents),
            StrideCard(
              child: Column(children: [
                Text(
                  'AIga faqat siz ruxsat bergan qismlar yuboriladi. '
                  'Bulutdagi AI uchun serverda qayta ishlanadigan ma’lumot mutlaqo maxfiy deb va’da qilinmaydi.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                for (final c in list)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: c['granted'] == true,
                    title: Text(_label('${c['scope']}')),
                    onChanged: (v) async {
                      await ref.read(repositoryProvider).setConsent('${c['scope']}', v);
                      setState(() { _future = ref.read(repositoryProvider).consents(); });
                    },
                  ),
              ]),
            ),
          ]);
        },
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.onTap, this.subtitle, this.danger = false});
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: StrideCard(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Space.minTarget),
            child: Row(children: [
              Icon(icon, color: danger ? context.c.danger : context.c.accent),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, style: Theme.of(context).textTheme.bodyLarge),
                  if (subtitle != null)
                    Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
              Icon(Icons.chevron_right, color: context.c.textSecondary),
            ]),
          ),
        ),
      );
}

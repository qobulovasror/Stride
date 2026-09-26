import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/privacy.dart';
import '../../state/providers.dart';
import '../../state/session_actions.dart';
import '../../state/settings.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import 'consent_form.dart';

/// Eski hisob yoki siyosat yangilangan: davom etishdan oldin rozilik so'raladi.
/// Rozilik bermaslik — hisobni o'chirish yoki chiqish (sog'liq ma'lumotisiz xizmat ishlamaydi).
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _special = false, _age = false, _busy = false;
  String? _error;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).post('/v1/me/privacy-consent', privacyConsentPayload());
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Rad etish ham rozilik kabi oson bo'lishi kerak (GDPR 7(3)): chiqish yoki hisobni o'chirish.
  Future<void> _signOut() async {
    final s = ref.read(settingsProvider);
    try {
      await ApiClient(baseUrl: s.baseUrl, token: s.token).post('/v1/auth/logout');
    } on ApiException {
      // Tarmoq bo'lmasa ham lokal chiqish bajariladi.
    }
    await endLocalSession(ref);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hisobni o‘chirish'),
        content: const Text('Hisobingiz va barcha ma’lumotingiz butunlay o‘chiriladi. Qaytarib bo‘lmaydi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Bekor qilish')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('O‘chirish')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(repositoryProvider).deleteAccount();
      await endLocalSession(ref);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: context.c.background,
        appBar: AppBar(
          title: const Text('Maxfiylik siyosati yangilandi'),
          automaticallyImplyLeading: false,
          backgroundColor: context.c.background,
          surfaceTintColor: Colors.transparent,
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
            children: [
              Text('Davom etish uchun ma’lumotlaringiz qanday saqlanishiga rozilik bering.', style: t.bodyLarge),
              const SizedBox(height: Space.md),
              ConsentForm(
                specialData: _special, age: _age,
                onSpecialData: (v) => setState(() => _special = v),
                onAge: (v) => setState(() => _age = v),
              ),
              if (_error != null) Text(_error!, style: TextStyle(color: context.c.danger)),
              const SizedBox(height: Space.lg),
              FilledButton(
                onPressed: _busy || !ConsentForm.complete(_special, _age) ? null : _accept,
                child: const Text('Roziman, davom etish'),
              ),
              const SizedBox(height: Space.sm),
              Text('Rozi bo‘lmasangiz, hisobdan chiqishingiz yoki barcha ma’lumotingizni o‘chirishingiz mumkin.',
                  style: t.bodyMedium),
              const SizedBox(height: Space.sm),
              OutlinedButton(onPressed: _busy ? null : _signOut, child: const Text('Chiqish')),
              TextButton(
                onPressed: _busy ? null : _delete,
                child: Text('Hisobni o‘chirish', style: TextStyle(color: context.c.danger)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

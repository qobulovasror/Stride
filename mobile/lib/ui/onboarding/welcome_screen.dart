import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../notifications/reminders.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../shell.dart';
import '../../l10n/privacy.dart';
import 'consent_form.dart';
import 'forgot_password_screen.dart';
import '../../state/device_timezone.dart';

/// Birinchi ochish: bir jumlada qiymat, namunaviy kun, keyin yo'l tanlash.
/// To'liq hayot anketasi majburiy emas.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _showAuth = false;
  bool _register = true;
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _consentSpecial = false, _consentAge = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.length < 8) {
      setState(() => _error = 'E-pochta va kamida 8 belgili parol kiriting.');
      return;
    }
    if (_register && !ConsentForm.complete(_consentSpecial, _consentAge)) {
      setState(() => _error = 'Hisob ochish uchun ikkala tasdiqni belgilang.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.post(_register ? '/v1/auth/register' : '/v1/auth/login', {
        'email': _email.text.trim(),
        'password': _password.text,
        // Aniqlanmasa yuborilmaydi — server standartini qo'yadi, ilova keyin tuzatadi.
        'timezone': ?await deviceTimezone(),
        if (_register) 'consent': privacyConsentPayload(),
      });
      final n = ref.read(settingsProvider.notifier);
      // Boshqa hisob bilan kirilsa, oldingi hisobning kesh va navbatdagi qaydlari unga yuborilmasin.
      final userId = res['userId'] as String;
      // `null` — oldingi hisob noma'lum (eski versiya yoki majburiy chiqish): ehtiyot uchun tozalanadi.
      if (n.lastUserId != userId) {
        await Reminders.instance.cancelAll();
        await ref.read(localDbProvider).wipe();
      }
      await n.setLastUserId(userId);
      await n.setToken(res['token'] as String);
      await n.setOnboarded(true);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AppShell()), (_) => false,
      );
    } on ApiException catch (e) {
      setState(() => _error = e.isOffline
          ? 'Serverga ulanib bo‘lmadi. Manzil: ${ref.read(settingsProvider).baseUrl}'
          : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editServer() async {
    final ctrl = TextEditingController(text: ref.read(settingsProvider).baseUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.serverAddress),
        content: TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'http://10.0.2.2:8787')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.save)),
        ],
      ),
    );
    if (ok != true) return;
    final url = ctrl.text.trim();
    if (!isAllowedBaseUrl(url)) {
      setState(() => _error = 'Manzil https bilan boshlanishi kerak (masalan https://stride.example.uz).');
      return;
    }
    await ref.read(settingsProvider.notifier).setBaseUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Space.screen, Space.xl, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
          ),
          children: [
            Text('Stride', style: t.headlineSmall?.copyWith(color: context.c.accent)),
            const SizedBox(height: Space.sm),
            Text(S.welcomeTitle, style: t.headlineSmall),
            const SizedBox(height: Space.md),
            Text(S.welcomeBody, style: t.bodyLarge),
            const SizedBox(height: Space.xl),
            _SampleDay(),
            const SizedBox(height: Space.xl),
            if (!_showAuth) ...[
              FilledButton(
                onPressed: () => setState(() {
                  _showAuth = true;
                  _register = true;
                }),
                child: const Text(S.signUp),
              ),
              const SizedBox(height: Space.sm),
              OutlinedButton(
                onPressed: () => setState(() {
                  _showAuth = true;
                  _register = false;
                }),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Space.primaryButton)),
                child: const Text(S.signIn),
              ),
            ] else ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text(S.signUp)),
                  ButtonSegment(value: false, label: Text(S.signIn)),
                ],
                selected: {_register},
                onSelectionChanged: (s) => setState(() => _register = s.first),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: S.email),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: const InputDecoration(labelText: S.password),
              ),
              if (!_register)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ForgotPasswordScreen(email: _email.text.trim()),
                    )),
                    child: const Text('Parolni unutdingizmi?'),
                  ),
                ),
              if (_register) ...[
                const SizedBox(height: Space.md),
                ConsentForm(
                  specialData: _consentSpecial, age: _consentAge,
                  onSpecialData: (v) => setState(() => _consentSpecial = v),
                  onAge: (v) => setState(() => _consentAge = v),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: Space.md),
                Text(_error!, style: TextStyle(color: context.c.danger)),
              ],
              const SizedBox(height: Space.lg),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_register ? S.signUp : S.signIn),
              ),
            ],
            const SizedBox(height: Space.md),
            TextButton(onPressed: _editServer, child: const Text(S.serverAddress)),
            const SizedBox(height: Space.md),
            Text(
              'Hisob reja va qaydlarni saqlash hamda tashqi AI yordamchisini ulash uchun kerak. '
              'Ma’lumotni istalgan vaqtda eksport qilish yoki o‘chirish mumkin.',
              style: t.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// Namunaviy kun — haqiqiy qaydlar bilan aralashmaydi, faqat ko'rsatish uchun.
class _SampleDay extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: context.c.surface,
        borderRadius: BorderRadius.circular(Space.radiusCard),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Namunaviy kun', style: t.bodyMedium),
        const SizedBox(height: Space.sm),
        Text('07:00 · Ertalabki kuch mashqi · 20 daqiqa', style: t.bodyLarge),
        Text('07:30 · Nonushta · 1 porsiya', style: t.bodyLarge),
        Text('23:00 · Kechki uyqu tayyorgarligi', style: t.bodyLarge),
        const SizedBox(height: Space.sm),
        Text('Har amal ichida: qanday bajariladi, nega kerak, qayerdan kelgan.', style: t.bodyMedium),
      ]),
    );
  }
}

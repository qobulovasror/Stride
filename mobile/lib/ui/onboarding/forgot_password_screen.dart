import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// Parolni tiklash: e-pochta → xatdagi 8 belgili kod → yangi parol.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});
  final String email;

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false, _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await f();
    } on ApiException catch (e) {
      if (mounted) setState(() => _message = e.isOffline ? 'Serverga ulanib bo‘lmadi.' : e.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Kutilmagan xato. Qayta urinib ko‘ring.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
        if (!_email.text.contains('@')) throw ApiException(400, 'invalid', 'E-pochtani kiriting.');
        final r = await ref.read(apiClientProvider).post('/v1/auth/password/forgot', {'email': _email.text.trim()});
        if (!mounted) return;
        setState(() {
          _codeSent = true;
          _message = '${r['message'] ?? 'Kod yuborildi.'}';
        });
      });

  Future<void> _reset() => _run(() async {
        if (_password.text.length < 8) throw ApiException(400, 'invalid', 'Yangi parol kamida 8 belgi bo‘lsin.');
        await ref.read(apiClientProvider).post('/v1/auth/password/reset', {
          'email': _email.text.trim(), 'code': _code.text.trim(), 'newPassword': _password.text,
        });
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Parol yangilandi. Yangi parol bilan kiring.')),
        );
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(title: const Text('Parolni tiklash'), backgroundColor: context.c.background),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
          children: [
            Text(
              _codeSent
                  ? 'E-pochtangizga kelgan 8 belgili kodni va yangi parolni kiriting. Kod 30 daqiqa amal qiladi.'
                  : 'Hisobingiz e-pochtasini kiriting — tiklash kodi yuboriladi.',
              style: t.bodyLarge,
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _email,
              enabled: !_codeSent,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'E-pochta'),
            ),
            if (_codeSent) ...[
              const SizedBox(height: Space.md),
              TextField(
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(labelText: 'Kod'),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'Yangi parol (kamida 8 belgi)'),
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: Space.md),
              Semantics(liveRegion: true, child: Text(_message!, style: t.bodyMedium)),
            ],
            const SizedBox(height: Space.lg),
            FilledButton(
              onPressed: _busy ? null : (_codeSent ? _reset : _send),
              child: Text(_codeSent ? 'Parolni yangilash' : 'Kod yuborish'),
            ),
            if (_codeSent) ...[
              TextButton(onPressed: _busy ? null : _send, child: const Text('Kodni qayta yuborish')),
              TextButton(
                onPressed: _busy ? null : () => setState(() {
                  _codeSent = false;
                  _message = null;
                }),
                child: const Text('E-pochtani o‘zgartirish'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

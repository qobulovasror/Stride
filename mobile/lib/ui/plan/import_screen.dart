import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import 'import_review_screen.dart';

/// Import oqimi: matn/fayl → ajratish → tekshirish → faollashtirish.
/// Uzoq jarayondan chiqish matnni yo'qotmaydi (server asl matnni saqlaydi).
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  final _ctrl = TextEditingController();
  final _label = TextEditingController();
  String _mime = 'text/plain';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    _label.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(repositoryProvider).startImport(
            text,
            _mime == 'auto' ? (text.startsWith('{') ? 'application/json' : 'text/markdown') : _mime,
            label: _label.text.trim().isEmpty ? null : _label.text.trim(),
          );
      if (!mounted) return;
      final id = res['importId'] as String;
      if (res['duplicate'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(S.duplicateImport)));
      }
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ImportReviewScreen(importId: id)),
      );
      if (mounted) ref.invalidate(plansProvider);
    } on ApiException catch (e) {
      setState(() => _error = e.isOffline ? '${S.offline}. Import uchun tarmoq kerak.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.importTitle),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Space.screen, 0, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
          ),
          children: [
            Text('Rejangiz matnini joylashtiring. Asl matn saqlanadi va har bir amal uning parchasiga bog‘lanadi.',
                style: t.bodyLarge),
            const SizedBox(height: Space.md),
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: context.c.softAccent,
                borderRadius: BorderRadius.circular(Space.radiusSmall),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.privacy_tip_outlined, size: 18, color: context.c.text),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'Bu matn ajratish uchun serverga va AI provayderiga yuboriladi. '
                    'Maxfiy ma’lumotni olib tashlashingiz mumkin.',
                    style: t.bodyMedium,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: Space.lg),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'text/plain', label: Text('Matn')),
                ButtonSegment(value: 'text/markdown', label: Text('Markdown')),
                ButtonSegment(value: 'application/json', label: Text('JSON')),
              ],
              selected: {_mime},
              onSelectionChanged: (s) => setState(() => _mime = s.first),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _label,
              decoration: const InputDecoration(labelText: 'Manba nomi (ixtiyoriy)', isDense: true),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _ctrl,
              maxLines: 14,
              minLines: 8,
              decoration: const InputDecoration(hintText: S.importPaste, alignLabelWithHint: true),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Text(_error!, style: TextStyle(color: context.c.danger)),
            ],
            const SizedBox(height: Space.lg),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text(S.importReview),
            ),
          ],
        ),
      ),
    );
  }
}

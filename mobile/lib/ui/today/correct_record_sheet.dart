import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../domain/models.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// B4: o'tgan qaydni tuzatish — oddiy qayta bosish emas, ogohlantirish va sabab bilan.
/// Eski qayd tarixda qoladi; statistika yangisini sanaydi.
class CorrectRecordSheet extends ConsumerStatefulWidget {
  const CorrectRecordSheet({super.key, required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  ConsumerState<CorrectRecordSheet> createState() => _CorrectRecordSheetState();
}

class _CorrectRecordSheetState extends ConsumerState<CorrectRecordSheet> {
  late String _status = const {'done', 'partial', 'skipped'}.contains(widget.occurrence.status) ? widget.occurrence.status : 'done';
  final _reason = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Tuzatish sababini yozing (masalan, "noto‘g‘ri bosgan edim").');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).correctRecord(widget.occurrence.id, {
        'status': _status, 'reason': _reason.text.trim(),
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      });
      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
      ref.invalidate(statsProvider);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.isOffline ? '${S.offline}. Tuzatish uchun tarmoq kerak.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Qaydni tuzatish', style: t.titleMedium),
          const SizedBox(height: Space.xs),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.history_edu_outlined, size: 18, color: context.c.warning),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(
                '${widget.occurrence.scheduledDate} dagi "${widget.occurrence.title}" qaydi o‘zgaradi. '
                'Eski qayd o‘chirilmaydi — tarixda sabab bilan qoladi, statistika yangisini sanaydi.',
                style: t.bodyMedium,
              ),
            ),
          ]),
          const SizedBox(height: Space.md),
          SegmentedButton<String>(
            segments: [
              for (final s in const ['done', 'partial', 'skipped']) ButtonSegment(value: s, label: Text(S.statusLabel(s))),
            ],
            selected: {_status},
            onSelectionChanged: (v) => setState(() => _status = v.first),
          ),
          const SizedBox(height: Space.md),
          TextField(controller: _reason, maxLength: 300, decoration: const InputDecoration(labelText: 'Nega tuzatilmoqda?')),
          TextField(controller: _note, maxLength: 2000, decoration: const InputDecoration(labelText: 'Izoh (ixtiyoriy)')),
          if (_error != null) Text(_error!, style: TextStyle(color: context.c.danger)),
          const SizedBox(height: Space.md),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Tuzatishni saqlash')),
        ]),
      ),
    );
  }
}

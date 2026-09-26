import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// Amalni qo'lda yaratish/tahrirlash. Har tahrir server tomonidagi
/// bitta taklif/qo'llash xizmatidan o'tadi va yangi reja versiyasini yaratadi.
class ActionEditorScreen extends ConsumerStatefulWidget {
  const ActionEditorScreen({super.key, required this.planId, required this.snapshot, this.existing});
  final String planId;
  final Map<String, dynamic> snapshot;
  final Map<String, dynamic>? existing;

  @override
  ConsumerState<ActionEditorScreen> createState() => _ActionEditorScreenState();
}

class _ActionEditorScreenState extends ConsumerState<ActionEditorScreen> {
  late final _title = TextEditingController(text: '${widget.existing?['title'] ?? ''}');
  late final _purpose = TextEditingController(text: '${widget.existing?['purpose'] ?? ''}');
  late final _why = TextEditingController(text: '${widget.existing?['whyForYou'] ?? ''}');
  late final _minimal = TextEditingController(text: '${widget.existing?['minimalVariant'] ?? ''}');
  late final _cue = TextEditingController(text: '${widget.existing?['cue'] ?? ''}');
  late final _duration = TextEditingController(
      text: widget.existing?['durationMin'] == null ? '' : '${widget.existing!['durationMin']}');
  late final _time = TextEditingController(
      text: '${(widget.existing?['scheduleRule'] as Map?)?['time'] ?? ''}');

  late String _domain = '${widget.existing?['domain'] ?? 'exercise'}';
  late String _kind = '${(widget.existing?['scheduleRule'] as Map?)?['kind'] ?? 'daily'}';
  late final Set<int> _days = {
    ...(((widget.existing?['scheduleRule'] as Map?)?['days'] as List?) ?? const [1, 3, 5]).map((e) => e as int),
  };
  late bool _locked = widget.existing?['lockedByUser'] == true;
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.existing == null;

  @override
  void dispose() {
    for (final c in [_title, _purpose, _why, _minimal, _cue, _duration, _time]) {
      c.dispose();
    }
    super.dispose();
  }

  String _slug(String s) {
    final base = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    return base.isEmpty ? 'amal-${DateTime.now().millisecondsSinceEpoch}' : base;
  }

  Map<String, dynamic> _scheduleRule() => switch (_kind) {
        'weekly' => {
            'kind': 'weekly',
            'days': (_days.toList()..sort()),
            if (_time.text.trim().isNotEmpty) 'time': _time.text.trim(),
          },
        _ => {'kind': 'daily', if (_time.text.trim().isNotEmpty) 'time': _time.text.trim()},
      };

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fields = <String, dynamic>{
        'title': _title.text.trim(),
        'domain': _domain,
        // Tahrirda bo'sh maydon ham yuboriladi: server uni tozalaydi (aks holda eski qiymat qolardi).
        if (!_isNew || _purpose.text.trim().isNotEmpty) 'purpose': _purpose.text.trim(),
        if (!_isNew || _why.text.trim().isNotEmpty) 'whyForYou': _why.text.trim(),
        if (!_isNew || _minimal.text.trim().isNotEmpty) 'minimalVariant': _minimal.text.trim(),
        if (!_isNew || _cue.text.trim().isNotEmpty) 'cue': _cue.text.trim(),
        if (int.tryParse(_duration.text.trim()) != null) 'durationMin': int.parse(_duration.text.trim()),
        'scheduleRule': _scheduleRule(),
        'lockedByUser': _locked,
      };
      final ops = _isNew
          ? [
              {
                'op': 'add_action',
                'action': {
                  'stableKey': _slug(_title.text.trim()),
                  'howSteps': const [],
                  'trackedMetrics': const [],
                  'evidenceClaimIds': const [],
                  'whyIsAiGuess': false,
                  ...fields,
                },
              }
            ]
          : [
              {'op': 'update_action', 'stableKey': widget.existing!['stableKey'], 'fields': fields}
            ];
      await ref.read(repositoryProvider).editPlan(
            widget.planId,
            ops.map((e) => Map<String, dynamic>.from(e)).toList(),
            _isNew ? 'Yangi amal qo‘shildi' : 'Amal tahrirlandi',
          );
      if (!mounted) return;
      ref.invalidate(planDetailProvider(widget.planId));
      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.isStale
          ? 'Reja shu orada yangilandi. Ekranni yangilab qayta urinib ko‘ring.'
          : e.isOffline
              ? '${S.offline}. Reja tahriri uchun tarmoq kerak.'
              : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Amalni o‘chirish'),
        content: const Text('Kelajakdagi sessiyalar olib tashlanadi. Eski qaydlar saqlanib qoladi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.delete)),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).editPlan(
        widget.planId,
        [{'op': 'remove_action', 'stableKey': widget.existing!['stableKey']}],
        'Amal olib tashlandi',
      );
      if (!mounted) return;
      ref.invalidate(planDetailProvider(widget.planId));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _dayNames = ['', 'Du', 'Se', 'Ch', 'Pa', 'Ju', 'Sh', 'Ya'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: Text(_isNew ? 'Yangi amal' : S.edit),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (!_isNew)
            IconButton(onPressed: _busy ? null : _delete, icon: const Icon(Icons.delete_outline), tooltip: S.delete),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Space.screen, 0, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
          ),
          children: [
            TextField(controller: _title, decoration: const InputDecoration(labelText: 'Nomi')),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String>(
              initialValue: _domain,
              decoration: const InputDecoration(labelText: 'Soha'),
              items: const [
                DropdownMenuItem(value: 'exercise', child: Text('Mashq')),
                DropdownMenuItem(value: 'nutrition', child: Text('Ovqatlanish')),
                DropdownMenuItem(value: 'sleep', child: Text('Uyqu')),
                DropdownMenuItem(value: 'screen', child: Text('Ekran vaqti')),
                DropdownMenuItem(value: 'spiritual', child: Text('Ma’naviy amal')),
                DropdownMenuItem(value: 'other', child: Text('Boshqa')),
              ],
              onChanged: (v) => setState(() => _domain = v ?? 'other'),
            ),
            const SizedBox(height: Space.md),
            TextField(controller: _purpose, decoration: const InputDecoration(labelText: 'Maqsadi')),
            const SizedBox(height: Space.md),
            TextField(
              controller: _why,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Nega aynan sizga', alignLabelWithHint: true),
            ),
            const SizedBox(height: Space.md),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _duration,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Davomiylik (daq)'),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: TextField(controller: _time, decoration: const InputDecoration(labelText: 'Vaqt (HH:MM)')),
              ),
            ]),
            const SizedBox(height: Space.md),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'daily', label: Text('Har kuni')),
                ButtonSegment(value: 'weekly', label: Text('Hafta kunlari')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            if (_kind == 'weekly') ...[
              const SizedBox(height: Space.md),
              Wrap(spacing: Space.sm, children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(_dayNames[d]),
                    selected: _days.contains(d),
                    onSelected: (s) => setState(() => s ? _days.add(d) : _days.remove(d)),
                  ),
              ]),
            ],
            const SizedBox(height: Space.md),
            // "Agar–unda" rejalash: aniq vaziyatga bog'langan niyat bajarilish ehtimolini oshiradi.
            TextField(
              controller: _cue,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Qachon? (signal)',
                hintText: 'Masalan: Nonushtadan keyin · Ishdan qaytgach',
                helperText: 'Amalni kundalik odatingizga bog‘lang — shunda unutish qiyinroq.',
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(controller: _minimal, decoration: const InputDecoration(labelText: S.minimalVariant)),
            const SizedBox(height: Space.md),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _locked,
              onChanged: (v) => setState(() => _locked = v),
              title: const Text('Bu qismini o‘zgartirma'),
              subtitle: Text('AI bu amalni o‘zgartirishni taklif qila olmaydi.',
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Text(_error!, style: TextStyle(color: context.c.danger)),
            ],
            const SizedBox(height: Space.lg),
            FilledButton(onPressed: _busy ? null : _save, child: const Text(S.save)),
          ],
        ),
      ),
    );
  }
}

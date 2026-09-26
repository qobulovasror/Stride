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

  /// Qo'lda tahrir doirasi: faqat bugun (sessiya chetlanishi) yoki bundan keyingi takrorlar.
  String _scope = 'future_occurrences';

  late final List<TextEditingController> _steps = [
    for (final h in (widget.existing?['howSteps'] as List? ?? const []))
      TextEditingController(text: '${(h as Map)['text'] ?? ''}'),
  ];

  /// Mashq miqdori: nomi, yondashuv, takror, og'irlik (rejadagi — haqiqiy natija emas).
  /// Har qator asl map bilan birga: tahrirda `restSec` kabi ko'rinmaydigan maydonlar yo'qolmaydi.
  late final List<ExerciseRow> _exercises = [
    for (final e in (((widget.existing?['plannedQuantity'] as Map?)?['exercises'] as List?) ?? const []))
      ExerciseRow.from(Map<String, dynamic>.from(e as Map)),
  ];
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.existing == null;

  @override
  void dispose() {
    for (final c in [_title, _purpose, _why, _minimal, _cue, _duration, _time, ..._steps, ..._exercises.expand((e) => e.controllers)]) {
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
    // Mashq qiymatlari server chegarasida (aks holda umumiy 400 xabari chiqardi).
    final problem = _exercises.map((e) => e.error()).whereType<String>().firstOrNull;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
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
        'howSteps': [
          for (final c in _steps)
            if (c.text.trim().isNotEmpty) {'text': c.text.trim()},
        ],
        if (_domain == 'exercise' && (_exercises.isNotEmpty || widget.existing?['plannedQuantity'] != null))
          'plannedQuantity': {
            ...Map<String, dynamic>.from((widget.existing?['plannedQuantity'] as Map?) ?? const {}),
            'exercises': [
              for (final e in _exercises)
                if (e.name.text.trim().isNotEmpty) e.toJson(),
            ],
          },
      };
      // "Faqat bugun" faqat miqdor, davomiylik va yengil variantni o'zgartira oladi (server qoidasi).
      // O'zgarmagan maydon yuborilmaydi — bugungi boshqa chetlanishlar bosib yozilmaydi.
      if (!_isNew && _scope == 'today') {
        final ex = widget.existing!;
        fields.removeWhere((k, v) =>
            !const {'durationMin', 'plannedQuantity', 'minimalVariant'}.contains(k) || _same(ex[k], v));
        if (fields.isEmpty) {
          setState(() => _error = 'Bugun uchun o‘zgarish yo‘q: davomiylik, miqdor yoki yengil variantni o‘zgartiring.');
          return;
        }
      }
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
      final res = await ref.read(repositoryProvider).editPlan(
            widget.planId,
            ops.map((e) => Map<String, dynamic>.from(e)).toList(),
            _isNew ? 'Yangi amal qo‘shildi' : 'Amal tahrirlandi',
            scope: _isNew ? 'future_occurrences' : _scope,
          );
      if (!mounted) return;
      if (!_isNew && _scope == 'today' && (res['regen'] as Map?)?['updated'] == 0) {
        setState(() => _error = 'Bugun bu amal rejada yo‘q — o‘zgarish qo‘llanmadi. "Bundan keyin" ni tanlang.');
        return;
      }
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

  static bool _same(dynamic a, dynamic b) => a?.toString() == b?.toString() || (a == null && b == '');

  bool get _todayOnly => !_isNew && _scope == 'today';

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
            if (!_isNew) ...[
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'today', label: Text('Faqat bugun')),
                  ButtonSegment(value: 'future_occurrences', label: Text('Bundan keyin')),
                ],
                selected: {_scope},
                onSelectionChanged: (v) => setState(() => _scope = v.first),
              ),
              const SizedBox(height: Space.xs),
              Text(
                _scope == 'today'
                    ? 'Faqat bugungi sessiya o‘zgaradi: davomiylik, miqdor va yengil variant. Reja o‘zgarmaydi.'
                    : 'Bugundan keyingi barcha takrorlar o‘zgaradi. O‘tgan qaydlar tegilmaydi.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: Space.md),
            ],
            TextField(controller: _title, enabled: !_todayOnly, decoration: const InputDecoration(labelText: 'Nomi')),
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
              onChanged: _todayOnly ? null : (v) => setState(() => _domain = v ?? 'other'),
            ),
            const SizedBox(height: Space.md),
            TextField(controller: _purpose, enabled: !_todayOnly, decoration: const InputDecoration(labelText: 'Maqsadi')),
            const SizedBox(height: Space.md),
            TextField(
              controller: _why,
              enabled: !_todayOnly,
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
                child: TextField(controller: _time, enabled: !_todayOnly, decoration: const InputDecoration(labelText: 'Vaqt (HH:MM)')),
              ),
            ]),
            const SizedBox(height: Space.md),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'daily', label: Text('Har kuni')),
                ButtonSegment(value: 'weekly', label: Text('Hafta kunlari')),
              ],
              selected: {_kind},
              onSelectionChanged: _todayOnly ? null : (s) => setState(() => _kind = s.first),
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
            if (!_todayOnly) _StepsEditor(steps: _steps, onChanged: () => setState(() {})),
            if (_domain == 'exercise') ...[
              const SizedBox(height: Space.md),
              _ExerciseEditor(rows: _exercises, onChanged: () => setState(() {})),
            ],
            const SizedBox(height: Space.md),
            // "Agar–unda" rejalash: aniq vaziyatga bog'langan niyat bajarilish ehtimolini oshiradi.
            TextField(
              controller: _cue,
              enabled: !_todayOnly,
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
              onChanged: _todayOnly ? null : (v) => setState(() => _locked = v),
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

/// Qanday bajariladi — qadamlar ro'yxati.
class _StepsEditor extends StatelessWidget {
  const _StepsEditor({required this.steps, required this.onChanged});
  final List<TextEditingController> steps;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Qadamlar', style: Theme.of(context).textTheme.labelLarge),
        for (final (i, c) in steps.indexed)
          Row(key: ObjectKey(c), children: [
            Expanded(child: TextField(controller: c, decoration: InputDecoration(labelText: '${i + 1}-qadam'))),
            IconButton(
              tooltip: 'Qadamni o‘chirish',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () {
                steps.removeAt(i).dispose();
                onChanged();
              },
            ),
          ]),
        TextButton.icon(
          onPressed: () {
            steps.add(TextEditingController());
            onChanged();
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Qadam qo‘shish'),
        ),
      ]);
}

/// Mashq qatori: asl map saqlanadi, faqat ko'rinadigan maydonlar ustiga yoziladi.
class ExerciseRow {
  ExerciseRow(this.original)
      : name = TextEditingController(text: '${original['name'] ?? ''}'),
        sets = TextEditingController(text: original['sets'] == null ? '' : '${original['sets']}'),
        reps = TextEditingController(text: original['reps'] == null ? '' : '${original['reps']}'),
        weight = TextEditingController(text: original['weightKg'] == null ? '' : '${original['weightKg']}');
  factory ExerciseRow.from(Map<String, dynamic> m) => ExerciseRow(m);

  final Map<String, dynamic> original;
  final TextEditingController name, sets, reps, weight;
  List<TextEditingController> get controllers => [name, sets, reps, weight];

  static num? _num(String s) => s.trim().isEmpty ? null : num.tryParse(s.trim().replaceAll(',', '.'));

  /// Server chegaralari (`types.ts` plannedQuantity): yondashuv 1–20, takror 1–500, og'irlik 0–500.
  String? error() {
    if (name.text.trim().isEmpty) return null;
    final label = name.text.trim();
    String? check(TextEditingController c, String what, num min, num max, {bool integer = true}) {
      if (c.text.trim().isEmpty) return null;
      final v = _num(c.text);
      if (v == null || (integer && v != v.roundToDouble()) || v < min || v > max) {
        return '$label: $what $min–$max oralig‘ida${integer ? ' butun son' : ''} bo‘lsin.';
      }
      return null;
    }
    return check(sets, 'yondashuv', 1, 20) ?? check(reps, 'takror', 1, 500) ?? check(weight, 'og‘irlik', 0, 500, integer: false);
  }

  Map<String, dynamic> toJson() {
    final out = Map<String, dynamic>.from(original)..['name'] = name.text.trim();
    void put(String k, TextEditingController c, {bool integer = true}) {
      final v = _num(c.text);
      if (v == null) {
        out.remove(k);
      } else {
        out[k] = integer ? v.round() : v;
      }
    }
    put('sets', sets);
    put('reps', reps);
    put('weightKg', weight, integer: false);
    return out;
  }
}

/// Mashq miqdori: har qatorda nom, yondashuv × takror, og'irlik.
class _ExerciseEditor extends StatelessWidget {
  const _ExerciseEditor({required this.rows, required this.onChanged});
  final List<ExerciseRow> rows;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Rejadagi mashq miqdori', style: Theme.of(context).textTheme.labelLarge),
        for (final (i, r) in rows.indexed)
          Padding(
            key: ObjectKey(r),
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Wrap(spacing: Space.sm, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 160, child: TextField(controller: r.name, decoration: const InputDecoration(labelText: 'Mashq'))),
              SizedBox(width: 72, child: TextField(controller: r.sets, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Yondashuv'))),
              SizedBox(width: 72, child: TextField(controller: r.reps, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Takror'))),
              SizedBox(width: 80, child: TextField(controller: r.weight, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'kg'))),
              IconButton(
                tooltip: 'Mashqni o‘chirish',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () {
                  for (final c in rows.removeAt(i).controllers) {
                    c.dispose();
                  }
                  onChanged();
                },
              ),
            ]),
          ),
        TextButton.icon(
          onPressed: () {
            rows.add(ExerciseRow(const {}));
            onChanged();
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Mashq qo‘shish'),
        ),
      ]);
}

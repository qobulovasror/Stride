import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../state/reminder_service.dart';
import '../../state/settings.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Bajarish rejimi. Soha bo'yicha alohida oqim, lekin bitta qayd yadrosi.
/// Holat har o'zgarishda SQLite ga yoziladi — ilova yopilsa ham tiklanadi.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  SessionDraft? _draft;
  bool _loading = true;
  int? _difficulty;
  final _noteCtrl = TextEditingController();

  Timer? _restTimer;
  int _restLeft = 0;
  Timer? _noteDebounce;
  bool _saving = false;

  /// Server bilan bir xil chegara (`completion_events.note`): uzun izoh qaydni rad ettirmasin.
  static const noteMax = 2000;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    _noteDebounce?.cancel();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final db = ref.read(localDbProvider);
    final existing = await db.draft(widget.occurrence.id);
    setState(() {
      _draft = existing ?? SessionDraft(occurrenceId: widget.occurrence.id, startedAt: DateTime.now());
      _difficulty = existing?.difficulty;
      _noteCtrl.text = existing?.note ?? '';
      _loading = false;
    });
    // Izoh ham qoralamaga yoziladi: ekrandan chiqilsa yo'qolmaydi.
    _noteCtrl.addListener(() {
      _noteDebounce?.cancel();
      _noteDebounce = Timer(const Duration(milliseconds: 400), () {
        final d = _draft;
        if (d != null && mounted && !_saving) _persist(d.copyWith(note: _noteCtrl.text));
      });
    });
    if (existing == null) await db.saveDraft(_draft!);
  }

  Future<void> _persist(SessionDraft d) async {
    // Yakunlangan sessiya qoralamasi qayta yozilmasin (ghost draft).
    if (_saving || !mounted) return;
    setState(() => _draft = d);
    await ref.read(localDbProvider).saveDraft(d);
  }

  void _haptic() {
    if (ref.read(settingsProvider).hapticsEnabled) HapticFeedback.lightImpact();
  }

  void _startRest(int seconds) {
    _restTimer?.cancel();
    setState(() => _restLeft = seconds);
    _restTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _restLeft = _restLeft - 1);
      if (_restLeft <= 0) {
        t.cancel();
        _haptic();
      }
    });
  }

  /// O'tkazib yuborish sababi (BCT 1.2 muammoni hal qilish): AI keyingi taklifda to'siqni hisobga oladi.
  Future<void> _skip() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.sm),
            child: Text('Nima xalaqit berdi? (ixtiyoriy)'),
          ),
          for (final r in skipReasons.entries)
            ListTile(title: Text(r.value), onTap: () => Navigator.pop(ctx, r.key)),
          ListTile(title: const Text('Aytmayman'), onTap: () => Navigator.pop(ctx, '')),
        ]),
      ),
    );
    if (reason == null) return; // oyna yopildi — hech narsa yozilmaydi
    await _finish('skipped', skipReason: reason.isEmpty ? null : reason);
  }

  static const skipReasons = {
    'time': 'Vaqt yetmadi',
    'fatigue': 'Charchoq yoki uyqusizlik',
    'pain': 'Og‘riq yoki kasallik',
    'motivation': 'Xohish bo‘lmadi',
    'environment': 'Sharoit yoki jihoz yo‘q',
    'forgot': 'Esdan chiqdi',
  };

  Future<void> _finish(String status, {String? skipReason}) async {
    // Ikki marta bosish ikki xil qayd (va soxta to'qnashuv) yaratmasin.
    if (_saving) return;
    setState(() => _saving = true);
    _noteDebounce?.cancel();
    final d = _draft!;
    final minimal = await ref.read(localDbProvider).minimalChoices();
    final payload = {
      ..._buildPayload(d),
      'skipReason': ?skipReason,
      // Yengil variant faqat haqiqatan bajarilgan (to'liq yoki qisman) natijaga yoziladi.
      if (minimal[widget.occurrence.id] == widget.occurrence.scheduledDate && (status == 'done' || status == 'partial'))
        'variant': 'minimal',
    };
    try {
      await ref.read(repositoryProvider).recordCompletion(
            occurrenceId: widget.occurrence.id,
            status: status,
            actualPayload: payload,
            difficulty: _difficulty,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
          );
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      rethrow;
    }
    ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
    ref.invalidate(syncStatusProvider);
    ref.invalidate(sessionDraftsProvider);
    // Natijalar ekrani IndexedStack ichida tirik turadi — qayddan keyin
    // statistikani ham yangilaymiz, aks holda eski sonlar ko'rinadi.
    ref.invalidate(statsProvider);
    await ref.read(reminderSyncProvider)();
    _haptic();
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.occurrence.title}: ${S.statusLabel(status)}')),
      );
    }
  }

  Map<String, dynamic> _buildPayload(SessionDraft d) {
    final o = widget.occurrence;
    return {
      'domain': o.domain,
      'startedAt': d.startedAt.toUtc().toIso8601String(),
      'elapsedMin': DateTime.now().difference(d.startedAt).inMinutes,
      if (d.sets.isNotEmpty) 'sets': d.sets,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return Scaffold(backgroundColor: context.c.background, body: const LoadingState());
    final o = widget.occurrence;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: Text(S.session),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
          children: [
            StrideCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: Space.xs),
                Text('${S.domainLabel(o.domain)}${o.durationMin != null ? ' · ${o.durationMin} daqiqa' : ''}',
                    style: Theme.of(context).textTheme.bodyMedium),
                if (o.minimalVariant != null) ...[
                  const SizedBox(height: Space.md),
                  _MinimalVariantRow(text: o.minimalVariant!),
                ],
              ]),
            ),
            const SizedBox(height: Space.md),
            switch (o.domain) {
              'exercise' => _ExerciseBody(
                  occurrence: o, draft: _draft!, onChanged: _persist,
                  restLeft: _restLeft, onRest: _startRest),
              'sleep' => _SleepBody(occurrence: o, draft: _draft!, onChanged: _persist),
              'nutrition' => _NutritionBody(occurrence: o, draft: _draft!, onChanged: _persist),
              'spiritual' => _SpiritualBody(occurrence: o),
              _ => _GenericBody(occurrence: o),
            },
            const SizedBox(height: Space.lg),
            const SectionTitle(S.difficulty),
            _DifficultyPicker(value: _difficulty, onChanged: (v) {
              setState(() => _difficulty = v);
              _persist(_draft!.copyWith(difficulty: v, clearDifficulty: v == null));
            }),
            const SizedBox(height: Space.lg),
            TextField(
              controller: _noteCtrl,
              maxLines: 3,
              maxLength: noteMax,
              decoration: const InputDecoration(labelText: S.note, alignLabelWithHint: true),
            ),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: _saving ? null : () => _finish('done'), child: const Text(S.finish)),
            const SizedBox(height: Space.sm),
            // Yarim bajarilgan ish to'liq bajarilgan deb ko'rsatilmaydi.
            OutlinedButton(
              onPressed: _saving ? null : () => _finish('partial'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Space.minTarget)),
              child: const Text(S.savePartial),
            ),
            const SizedBox(height: Space.sm),
            TextButton(
              onPressed: _saving ? null : _skip,
              child: const Text(S.skipped),
            ),
            const SizedBox(height: Space.sm),
            Text(
              'Chiqib ketsangiz ham sessiya saqlanadi va keyin davom ettiriladi.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _MinimalVariantRow extends StatelessWidget {
  const _MinimalVariantRow({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
        ),
        child: Row(children: [
          Icon(Icons.bolt_outlined, size: 18, color: context.c.text),
          const SizedBox(width: Space.sm),
          Expanded(child: Text('${S.minimalVariant}: $text', style: Theme.of(context).textTheme.bodyLarge)),
        ]),
      );
}

/// Mashq: yondashuv bo'yicha HAQIQIY natija. Rejadagi qiymat alohida ko'rinadi.
class _ExerciseBody extends StatelessWidget {
  const _ExerciseBody({
    required this.occurrence, required this.draft, required this.onChanged,
    required this.restLeft, required this.onRest,
  });
  final ActionOccurrence occurrence;
  final SessionDraft draft;
  final ValueChanged<SessionDraft> onChanged;
  final int restLeft;
  final ValueChanged<int> onRest;

  List<Map<String, dynamic>> get _plannedExercises {
    final raw = occurrence.plannedQuantity?['exercises'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final planned = _plannedExercises;
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < planned.length; i++) ...[
        _ExerciseCard(
          index: i,
          planned: planned[i],
          sets: draft.sets.where((s) => s['exerciseIndex'] == i).toList(),
          onAddSet: (reps, weight) {
            final next = [...draft.sets, {'exerciseIndex': i, 'name': planned[i]['name'], 'reps': reps, 'weightKg': weight}];
            onChanged(draft.copyWith(sets: next));
            final rest = planned[i]['restSec'];
            if (rest is int && rest > 0) onRest(rest);
          },
          onRemoveLast: () {
            final list = [...draft.sets];
            final idx = list.lastIndexWhere((s) => s['exerciseIndex'] == i);
            if (idx >= 0) list.removeAt(idx);
            onChanged(draft.copyWith(sets: list));
          },
        ),
        const SizedBox(height: Space.sm),
      ],
      if (planned.isEmpty)
        StrideCard(child: Text('Mashq miqdori rejada ko‘rsatilmagan. Natijani izohda yozishingiz mumkin.', style: t.bodyLarge)),
      if (restLeft > 0) ...[
        const SizedBox(height: Space.sm),
        StrideCard(
          child: Row(children: [
            Icon(Icons.timer_outlined, color: context.c.accent),
            const SizedBox(width: Space.md),
            Expanded(child: Text('${S.restTimer}: $restLeft s', style: t.titleMedium)),
          ]),
        ),
      ],
    ]);
  }
}

class _ExerciseCard extends StatefulWidget {
  const _ExerciseCard({
    required this.index, required this.planned, required this.sets,
    required this.onAddSet, required this.onRemoveLast,
  });
  final int index;
  final Map<String, dynamic> planned;
  final List<Map<String, dynamic>> sets;
  final void Function(int reps, double? weight) onAddSet;
  final VoidCallback onRemoveLast;

  @override
  State<_ExerciseCard> createState() => _ExerciseCardState();
}

class _ExerciseCardState extends State<_ExerciseCard> {
  late final TextEditingController _reps =
      TextEditingController(text: '${widget.planned['reps'] ?? ''}');
  late final TextEditingController _weight =
      TextEditingController(text: widget.planned['weightKg'] == null ? '' : '${widget.planned['weightKg']}');

  @override
  void dispose() {
    _reps.dispose();
    _weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final plannedSets = widget.planned['sets'];
    return StrideCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${widget.planned['name']}', style: t.titleMedium),
        const SizedBox(height: Space.xs),
        Text(
          '${S.plannedAmount}: ${plannedSets ?? '?'}×${widget.planned['reps'] ?? '?'}'
          '${widget.planned['weightKg'] != null ? ' · ${widget.planned['weightKg']} kg' : ''}',
          style: t.bodyMedium,
        ),
        const SizedBox(height: Space.md),
        if (widget.sets.isEmpty)
          Text('${S.actualAmount}: hali qayd yo‘q', style: t.bodyMedium)
        else
          for (var i = 0; i < widget.sets.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Text(
                '${S.setNo} ${i + 1}: ${widget.sets[i]['reps']} marta'
                '${widget.sets[i]['weightKg'] != null ? ' · ${widget.sets[i]['weightKg']} kg' : ''}',
                style: t.bodyLarge,
              ),
            ),
        const SizedBox(height: Space.md),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _reps,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Takror', isDense: true),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: TextField(
              controller: _weight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'kg', isDense: true),
            ),
          ),
        ]),
        const SizedBox(height: Space.sm),
        Row(children: [
          Expanded(
            child: FilledButton.tonal(
              onPressed: () {
                final r = int.tryParse(_reps.text.trim());
                if (r == null) return;
                widget.onAddSet(r, double.tryParse(_weight.text.trim().replaceAll(',', '.')));
              },
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(Space.minTarget)),
              child: const Text(S.addSet),
            ),
          ),
          if (widget.sets.isNotEmpty) ...[
            const SizedBox(width: Space.sm),
            IconButton.outlined(
              onPressed: widget.onRemoveLast,
              tooltip: 'Oxirgi yondashuvni o‘chirish',
              constraints: const BoxConstraints(minWidth: Space.minTarget, minHeight: Space.minTarget),
              icon: const Icon(Icons.undo),
            ),
          ],
        ]),
      ]),
    );
  }
}

/// Uyqu: kechki tayyorgarlik va ertalabki qayd. Yarim tundan o'tadi va bo'laklanadi.
class _SleepBody extends ConsumerStatefulWidget {
  const _SleepBody({required this.occurrence, required this.draft, required this.onChanged});
  final ActionOccurrence occurrence;
  final SessionDraft draft;
  final ValueChanged<SessionDraft> onChanged;

  @override
  ConsumerState<_SleepBody> createState() => _SleepBodyState();
}

class _SleepBodyState extends ConsumerState<_SleepBody> {
  bool _saving = false;

  /// Bo'laklar qoralamada saqlanadi — ilova yopilsa ham tiklanadi.
  List<({DateTime start, DateTime end, String kind})> get _segments => [
        for (final s in widget.draft.sleepSegments)
          (start: DateTime.parse(s['start'] as String), end: DateTime.parse(s['end'] as String), kind: s['kind'] as String),
      ];

  void _setSegments(List<({DateTime start, DateTime end, String kind})> list) => widget.onChanged(widget.draft.copyWith(
        sleepSegments: [
          for (final s in list) {'start': s.start.toIso8601String(), 'end': s.end.toIso8601String(), 'kind': s.kind},
        ],
      ));

  Future<void> _addSegment() async {
    final now = DateTime.now();
    final start = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 23, minute: 0),
      helpText: 'Uyquga yotgan vaqt',
    );
    if (start == null || !mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 6, minute: 30),
      helpText: 'Uyg‘ongan vaqt',
    );
    if (end == null) return;
    var startAt = DateTime(now.year, now.month, now.day, start.hour, start.minute);
    var endAt = DateTime(now.year, now.month, now.day, end.hour, end.minute);
    // Yarim tundan o'tgan bo'lak: yotish vaqti uyg'onishdan kech bo'lsa, kun oldingi.
    if (!endAt.isAfter(startAt)) startAt = startAt.subtract(const Duration(days: 1));
    final current = _segments;
    _setSegments([...current, (start: startAt, end: endAt, kind: current.isEmpty ? 'main' : 'post_fajr')]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final segments = _segments;
    final total = segments.fold<int>(0, (s, x) => s + x.end.difference(x.start).inMinutes);
    return StrideCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Uyqu bo‘laklari', style: t.titleMedium),
        const SizedBox(height: Space.xs),
        Text('Bomdod uchun uyg‘onish bo‘lsa, ikkinchi bo‘lak qo‘shing.', style: t.bodyMedium),
        const SizedBox(height: Space.md),
        for (final s in segments)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Text(
              '${_hhmm(s.start)} → ${_hhmm(s.end)} · ${s.end.difference(s.start).inMinutes} daqiqa'
              '${s.kind == 'post_fajr' ? ' (bomdoddan keyin)' : ''}',
              style: t.bodyLarge,
            ),
          ),
        if (segments.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Text('Jami: ${total ~/ 60} soat ${total % 60} daqiqa', style: t.labelLarge),
        ],
        const SizedBox(height: Space.md),
        OutlinedButton.icon(
          onPressed: _addSegment,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Bo‘lak qo‘shish'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Space.minTarget)),
        ),
        if (segments.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          FilledButton.tonal(
            onPressed: _saving ? null : () async {
              setState(() => _saving = true);
              try {
                for (final s in segments) {
                  await ref.read(repositoryProvider).recordSleep(startAt: s.start, endAt: s.end, kind: s.kind);
                }
                if (mounted) _setSegments(const []);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Uyqu qaydi saqlandi')));
                }
              } finally {
                if (mounted) setState(() => _saving = false);
              }
            },
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(Space.minTarget)),
            child: const Text('Uyqu qaydini saqlash'),
          ),
        ],
      ]),
    );
  }

  String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Ovqatlanish: porsiya va mos almashtirish.
class _NutritionBody extends StatefulWidget {
  const _NutritionBody({required this.occurrence, required this.draft, required this.onChanged});
  final ActionOccurrence occurrence;
  final SessionDraft draft;
  final ValueChanged<SessionDraft> onChanged;

  @override
  State<_NutritionBody> createState() => _NutritionBodyState();
}

class _NutritionBodyState extends State<_NutritionBody> {
  final _substitute = TextEditingController();

  @override
  void dispose() {
    _substitute.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meals = widget.occurrence.plannedQuantity?['meals'];
    final list = meals is List ? meals.whereType<Map>().toList() : const [];
    final t = Theme.of(context).textTheme;
    return StrideCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Ovqat', style: t.titleMedium),
        const SizedBox(height: Space.sm),
        if (list.isEmpty)
          Text('Rejada taom ko‘rsatilmagan.', style: t.bodyMedium)
        else
          for (final m in list)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: widget.draft.sets.any((s) => s['meal'] == m['name']),
              onChanged: (v) {
                final next = [...widget.draft.sets];
                if (v == true) {
                  next.add({'meal': m['name'], 'portion': m['portion'], 'unit': m['unit']});
                } else {
                  next.removeWhere((s) => s['meal'] == m['name']);
                }
                widget.onChanged(widget.draft.copyWith(sets: next));
              },
              title: Text('${m['name']}', style: t.bodyLarge),
              subtitle: Text('${S.plannedAmount}: ${m['portion'] ?? 1} ${m['unit'] ?? 'porsiya'}', style: t.bodyMedium),
            ),
        const SizedBox(height: Space.sm),
        TextField(
          controller: _substitute,
          decoration: const InputDecoration(labelText: 'Mos almashtirish (ixtiyoriy)', isDense: true),
          onSubmitted: (v) {
            if (v.trim().isEmpty) return;
            widget.onChanged(widget.draft.copyWith(sets: [...widget.draft.sets, {'substitute': v.trim()}]));
            _substitute.clear();
          },
        ),
      ]),
    );
  }
}

/// Ma'naviy amal: vaqt, foydalanuvchi tanlagan yo'riqnoma, ixtiyoriy shaxsiy qayd.
/// Boshqa sohaning yuklama algoritmi bu yerga ko'chirilmaydi.
class _SpiritualBody extends StatelessWidget {
  const _SpiritualBody({required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return StrideCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(occurrence.title, style: t.titleMedium),
        if (occurrence.scheduledTime != null) ...[
          const SizedBox(height: Space.xs),
          Text('Vaqt: ${occurrence.scheduledTime} (siz tanlagan jadvaldan)', style: t.bodyMedium),
        ],
        const SizedBox(height: Space.md),
        if (occurrence.howSteps.isEmpty)
          Text('Yo‘riqnoma kiritilmagan.', style: t.bodyMedium)
        else
          for (final s in occurrence.howSteps)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Text('• ${s['text']}', style: t.bodyLarge),
            ),
        const SizedBox(height: Space.md),
        Text('Qayd ixtiyoriy. Ball yoki musobaqa yo‘q.', style: t.bodyMedium),
      ]),
    );
  }
}

class _GenericBody extends StatelessWidget {
  const _GenericBody({required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  Widget build(BuildContext context) => StrideCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (occurrence.howSteps.isEmpty)
            Text('Qadamlar kiritilmagan.', style: Theme.of(context).textTheme.bodyMedium)
          else
            for (final s in occurrence.howSteps)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: Text('• ${s['text']}', style: Theme.of(context).textTheme.bodyLarge),
              ),
        ]),
      );
}

class _DifficultyPicker extends StatelessWidget {
  const _DifficultyPicker({required this.value, required this.onChanged});
  final int? value;
  final ValueChanged<int?> onChanged;

  /// Shkala ma'nosi yozilgan: 1 = juda oson … 5 = juda qiyin (raqamning o'zi ma'no bermaydi).
  static const labels = ['', 'Juda oson', 'Oson', 'O‘rtacha', 'Qiyin', 'Juda qiyin'];

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: Space.sm,
          children: [
            for (var i = 1; i <= 5; i++)
              Semantics(
                label: '$i — ${labels[i]}',
                excludeSemantics: true,
                selected: value == i,
                button: true,
                // Ichki semantika olib tashlangani uchun TalkBack bosishi shu yerda beriladi.
                onTap: () => onChanged(value == i ? null : i),
                child: ChoiceChip(
                  label: SizedBox(
                    width: 36,
                    height: 28,
                    child: Center(child: Text('$i', style: const TextStyle(fontSize: 15))),
                  ),
                  selected: value == i,
                  onSelected: (s) => onChanged(s ? i : null),
                  selectedColor: context.c.accent,
                  labelStyle: TextStyle(color: value == i ? context.c.onAccent : context.c.text),
                ),
              ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Text(
          value == null ? '1 — juda oson · 5 — juda qiyin' : '$value — ${labels[value!]}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ]);
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../state/reminder_service.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Bitta jamlangan ko'rib chiqish oynasi: nima o'zgaradi → oldin/keyin → nega →
/// qaysi qayd/manba → qachondan → qabul/tuzatish/qoldirish.
/// Ichki AI, import va tashqi AI takliflari shu ekrandan o'tadi.
class ProposalScreen extends ConsumerStatefulWidget {
  const ProposalScreen({super.key, required this.proposalId});
  final String proposalId;

  @override
  ConsumerState<ProposalScreen> createState() => _ProposalScreenState();
}

class _ProposalScreenState extends ConsumerState<ProposalScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _busy = false;

  /// Qaysi operatsiyalar qabul qilinadi (Amershi G9: hammasini emas, keraklisini).
  Set<int>? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await ref.read(repositoryProvider).proposalDetail(widget.proposalId);
      setState(() {
        _data = d;
        _error = null;
        _selected ??= {for (var i = 0; i < (d['opSummaries'] as List? ?? const []).length; i++) i};
      });
    } on ApiException catch (e) {
      setState(() => _error = e.isOffline ? '${S.offline}. Taklifni ko‘rish uchun tarmoq kerak.' : e.message);
    }
  }

  Future<void> _decide(bool accept, {String? reason, String? persistence}) async {
    setState(() => _busy = true);
    try {
      final total = (_data?['opSummaries'] as List? ?? const []).length;
      final chosen = _selected;
      await ref.read(repositoryProvider).decideProposal(
            widget.proposalId,
            accept: accept,
            declineReason: reason,
            declinePersistence: persistence,
            selectedOps: accept && chosen != null && chosen.length < total ? (chosen.toList()..sort()) : null,
          );
      if (!mounted) return;
      ref.invalidate(pendingProposalsProvider);
      ref.invalidate(plansProvider);
      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
      ref.invalidate(statsProvider);
      await ref.read(reminderSyncProvider)();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(accept ? 'Yangi reja versiyasi yaratildi' : 'Reja o‘zgarmadi')),
      );
    } on ApiException catch (e) {
      final msg = e.isStale ? S.staleProposal : e.message;
      await _load();
      // Qayta yuklash xabarni o'chirmasin: foydalanuvchi nega o'tmaganini ko'rishi kerak.
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final choice = await showModalBottomSheet<({String? reason, String persistence})>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => _RejectSheet(),
    );
    if (choice == null) return;
    await _decide(false, reason: choice.reason, persistence: choice.persistence);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.proposalReview),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: _data == null
          ? (_error != null ? ErrorState(message: S.errorGeneric, hint: _error, onRetry: _load) : const LoadingState())
          : _body(t),
      bottomNavigationBar: _data == null ? null : _actions(),
    );
  }

  Widget _body(TextTheme t) {
    final p = Map<String, dynamic>.from(_data!['proposal'] as Map);
    final diff = _data!['diff'] == null ? null : Map<String, dynamic>.from(_data!['diff'] as Map);
    final warnings = (_data!['warnings'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final claims = (p['unverified_claims'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final assumptions = (p['assumptions'] as List? ?? []).map((e) => '$e').toList();
    final isStale = _data!['isStale'] == true;

    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
      children: [
        if (isStale) ...[
          StrideCard(
            border: context.c.warning,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.update, color: context.c.warning),
              const SizedBox(width: Space.md),
              Expanded(child: Text(S.staleProposal, style: t.bodyLarge)),
            ]),
          ),
          const SizedBox(height: Space.md),
        ],
        StrideCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p['title']}', style: t.titleMedium),
            const SizedBox(height: Space.xs),
            Text(_originLabel(p), style: t.bodyMedium),
            const SizedBox(height: Space.md),
            Text('${p['summary']}', style: t.bodyLarge),
          ]),
        ),
        if (_data!['canAccept'] == true && (_data!['opSummaries'] as List? ?? const []).length > 1) ...[
          const SizedBox(height: Space.lg),
          const SectionTitle('Qaysi o‘zgarishlarni qabul qilasiz?'),
          for (final (i, label) in (_data!['opSummaries'] as List).map((e) => '$e').indexed)
            CheckboxListTile(
              value: _selected?.contains(i) ?? true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(label),
              onChanged: (v) => setState(() => v == true ? _selected!.add(i) : _selected!.remove(i)),
            ),
          Text('Oldin/keyin farqi quyida butun taklif uchun ko‘rsatilgan.', style: t.bodyMedium),
        ],
        const SizedBox(height: Space.lg),
        const SectionTitle('${S.before} / ${S.after}'),
        if (diff == null)
          Text('Farqni hisoblab bo‘lmadi: ${_data!['applyError'] ?? ''}', style: t.bodyMedium)
        else
          _DiffView(diff: diff),
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          const SectionTitle('To‘qnashuvlar'),
          for (final w in warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.warning_amber_outlined, size: 18, color: context.c.warning),
                const SizedBox(width: Space.sm),
                Expanded(child: Text('${w['message']}', style: t.bodyLarge)),
              ]),
            ),
        ],
        if (p['rationale'] != null) ...[
          const SizedBox(height: Space.lg),
          const SectionTitle(S.whyChange),
          Text('${p['rationale']}', style: t.bodyLarge),
        ],
        if (assumptions.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          const SectionTitle(S.assumptions),
          for (final a in assumptions)
            Padding(padding: const EdgeInsets.only(bottom: Space.xs), child: Text('• $a', style: t.bodyLarge)),
        ],
        if (claims.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          const SectionTitle(S.unverifiedClaim),
          for (final c in claims)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: StrideCard(
                border: context.c.warning,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${c['claim']}', style: t.bodyLarge),
                  const SizedBox(height: Space.xs),
                  Text('${c['reason']}', style: t.bodyMedium),
                ]),
              ),
            ),
        ],
        const SizedBox(height: Space.lg),
        StrideCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${S.effectiveFrom}: ${'${p['effective_from'] ?? ''}'.padRight(10).substring(0, 10)}',
                style: t.bodyLarge),
            const SizedBox(height: Space.xs),
            Text('Doira: ${_scopeLabel('${p['scope']}')}', style: t.bodyMedium),
            const SizedBox(height: Space.xs),
            Text('Eski qaydlar va o‘tgan sessiyalar o‘zgarmaydi.', style: t.bodyMedium),
          ]),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(_error!, style: TextStyle(color: context.c.danger)),
        ],
      ],
    );
  }

  Widget _actions() {
    final canAccept = _data!['canAccept'] == true;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Space.screen),
        child: Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : _reject,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Space.primaryButton)),
              child: const Text(S.reject),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: FilledButton(
              onPressed: _busy || !canAccept || (_selected?.isEmpty ?? false) ? null : () => _decide(true),
              child: Text(_isPartial ? 'Tanlanganini qabul qilish' : S.accept),
            ),
          ),
        ]),
      ),
    );
  }

  bool get _isPartial {
    final total = (_data?['opSummaries'] as List? ?? const []).length;
    return _selected != null && total > 1 && _selected!.length < total;
  }

  static String _originLabel(Map<String, dynamic> p) => switch ('${p['origin']}') {
        'ai_chat' => 'Ilova ichidagi AI taklifi',
        'mcp' => 'Tashqi AI yordamchisi: ${p['origin_client'] ?? 'noma’lum'}',
        'import' => 'Import taklifi',
        _ => 'Siz kiritdingiz',
      };

  static String _scopeLabel(String s) => switch (s) {
        'today' => 'Faqat bugun',
        'phase_rule' => 'Bosqich qoidasi',
        _ => 'Bundan keyingi takrorlar',
      };
}

class _DiffView extends StatelessWidget {
  const _DiffView({required this.diff});
  final Map<String, dynamic> diff;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final added = (diff['addedActions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final removed = (diff['removedActions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final changed = (diff['changedActions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    if (added.isEmpty && removed.isEmpty && changed.isEmpty) {
      return Text('Amallarda o‘zgarish yo‘q.', style: t.bodyMedium);
    }
    return Column(children: [
      for (final a in added)
        _row(context, Icons.add_circle_outline, context.c.accent, 'Yangi amal: ${a['title']}', null),
      for (final r in removed)
        _row(context, Icons.remove_circle_outline, context.c.danger, 'Olib tashlanadi: ${r['title']}', null),
      for (final c in changed)
        StrideCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['title']}', style: t.labelLarge),
            const SizedBox(height: Space.sm),
            for (final f in (c['fields'] as List).map((e) => Map<String, dynamic>.from(e as Map)))
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_fieldLabel('${f['field']}'), style: t.bodyMedium),
                  Text('${S.before}: ${_fmt(f['before'])}', style: t.bodyLarge),
                  Text('${S.after}: ${_fmt(f['after'])}',
                      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700, color: context.c.accent)),
                ]),
              ),
          ]),
        ),
    ]);
  }

  static Widget _row(BuildContext context, IconData icon, Color color, String text, String? sub) => Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: StrideCard(
          child: Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: Space.md),
            Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyLarge)),
          ]),
        ),
      );

  static String _fieldLabel(String f) => switch (f) {
        'durationMin' => 'Davomiylik (daqiqa)',
        'plannedQuantity' => 'Rejadagi miqdor',
        'scheduleRule' => 'Jadval',
        'title' => 'Nomi',
        'minimalVariant' => S.minimalVariant,
        'whyForYou' => 'Nega aynan sizga',
        _ => f,
      };

  static String _fmt(dynamic v) => formatPlanValue(v);
}

class _RejectSheet extends StatefulWidget {
  @override
  State<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends State<_RejectSheet> {
  final _reason = TextEditingController();
  String _persistence = 'once';

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.screen, Space.lg, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(S.reject, style: t.titleMedium),
        const SizedBox(height: Space.xs),
        Text('Sabab ixtiyoriy. Bir martalik rad etish doimiy didga aylanmaydi.', style: t.bodyMedium),
        const SizedBox(height: Space.lg),
        Wrap(spacing: Space.sm, children: [
          for (final r in const ['Vaqtim yo‘q', 'Bu menga yoqmaydi', 'Hozir mos emas'])
            ActionChip(label: Text(r), onPressed: () => setState(() => _reason.text = r)),
        ]),
        const SizedBox(height: Space.md),
        TextField(controller: _reason, decoration: const InputDecoration(labelText: 'Sabab (ixtiyoriy)', isDense: true)),
        const SizedBox(height: Space.md),
        RadioGroup<String>(
          groupValue: _persistence,
          onChanged: (v) => setState(() => _persistence = v ?? 'once'),
          child: const Column(children: [
            RadioListTile<String>(value: 'once', title: Text(S.rejectOnce), contentPadding: EdgeInsets.zero),
            RadioListTile<String>(value: 'never_again', title: Text(S.rejectAlways), contentPadding: EdgeInsets.zero),
          ]),
        ),
        const SizedBox(height: Space.md),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
            persistence: _persistence,
          )),
          child: const Text(S.reject),
        ),
      ]),
    );
  }
}

const _days = ['', 'Du', 'Se', 'Chor', 'Pay', 'Ju', 'Sha', 'Ya'];

/// Rejadagi miqdor va jadval inson o'qiydigan ko'rinishda (xom JSON emas).
String formatPlanValue(dynamic v) {
  if (v == null) return '—';
  if (v is Map) {
    final m = Map<String, dynamic>.from(v);
    if (m['kind'] != null) {
      final days = switch (m['kind']) {
        'daily' => 'Har kuni',
        'weekly' => (m['days'] as List).map((d) => _days[d as int]).join(', '),
        'interval' => 'Har ${m['everyDays']} kunda',
        'once' => '${m['on']}',
        _ => '${m['kind']}',
      };
      return m['time'] == null ? days : '$days · ${m['time']}';
    }
    final parts = <String>[
      for (final e in (m['exercises'] as List? ?? const []).cast<Map>())
        [
          e['name'],
          if (e['sets'] != null && e['reps'] != null) '${e['sets']}×${e['reps']}',
          if (e['weightKg'] != null) '${e['weightKg']} kg',
        ].join(' '),
      for (final e in (m['meals'] as List? ?? const []).cast<Map>())
        '${e['name']}${e['portion'] != null ? ' ${e['portion']} ${e['unit'] ?? ''}'.trimRight() : ''}',
      if (m['sleep'] is Map) 'Uyqu ${(m['sleep'] as Map)['targetHours'] ?? ''} soat'.trim(),
      if (m['count'] != null) '${m['count']} marta',
      if (m['minutes'] != null) '${m['minutes']} daqiqa',
    ];
    return parts.isEmpty ? '—' : parts.join('; ');
  }
  if (v is List) return v.isEmpty ? '—' : v.map(formatPlanValue).join('; ');
  return '$v';
}

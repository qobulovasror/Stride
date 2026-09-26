import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../state/reminder_service.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Import tekshiruvi: ajratilgan obyektlar, ishonch belgilari va
/// AJRATILMAGAN parchalar. Foydali paragraf jim yo'qolmaydi.
class ImportReviewScreen extends ConsumerStatefulWidget {
  const ImportReviewScreen({super.key, required this.importId});
  final String importId;

  @override
  ConsumerState<ImportReviewScreen> createState() => _ImportReviewScreenState();
}

class _ImportReviewScreenState extends ConsumerState<ImportReviewScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _busy = false;
  final Set<String> _excluded = {};
  final Map<int, String> _segmentDecisions = {};
  final Map<int, String> _segmentTargets = {};
  /// Faollashtirishdan oldin qilingan tuzatishlar: stableKey -> maydonlar.
  final Map<String, Map<String, dynamic>> _edits = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await ref.read(repositoryProvider).importDetail(widget.importId);
      setState(() => _data = d);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }


  static const _dayNames = ['', 'Du', 'Se', 'Ch', 'Pa', 'Ju', 'Sh', 'Ya'];

  Map<String, dynamic> _effective(Map<String, dynamic> a) => {
        ...a,
        ...(_edits['${a['stableKey']}'] ?? const {}),
      };

  String _actionSummary(Map<String, dynamic> a) {
    final e = _effective(a);
    final rule = Map<String, dynamic>.from(e['scheduleRule'] as Map);
    final when = switch (rule['kind']) {
      'weekly' => (rule['days'] as List).map((d) => _dayNames[d as int]).join(', '),
      'daily' => 'Har kuni',
      _ => '${rule['kind']}',
    };
    return [
      S.domainLabel('${e['domain']}'),
      when,
      if (rule['time'] != null) '${rule['time']}',
      if (e['durationMin'] != null) '${e['durationMin']} daq',
    ].join(' · ');
  }

  /// Faollashtirishdan OLDIN tuzatish. Server maydonlarni domen sxemasi bilan
  /// tekshiradi, shuning uchun noto'g'ri qiymat faol sessiyaga tushmaydi.
  Future<void> _editAction(Map<String, dynamic> a) async {
    final key = '${a['stableKey']}';
    final e = _effective(a);
    final rule = Map<String, dynamic>.from(e['scheduleRule'] as Map);
    final title = TextEditingController(text: '${e['title']}');
    final duration = TextEditingController(text: e['durationMin'] == null ? '' : '${e['durationMin']}');
    final time = TextEditingController(text: '${rule['time'] ?? ''}');
    var kind = '${rule['kind']}' == 'weekly' ? 'weekly' : 'daily';
    final days = <int>{...((rule['days'] as List?) ?? const [1, 3, 5]).map((d) => d as int)};

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.fromLTRB(
            Space.screen, Space.lg, Space.screen, MediaQuery.viewInsetsOf(ctx).bottom + Space.xl,
          ),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(S.importFixAction, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: Space.xs),
              Text(S.importFixHint, style: Theme.of(ctx).textTheme.bodyMedium),
              const SizedBox(height: Space.lg),
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Nomi')),
              const SizedBox(height: Space.md),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: duration,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Davomiylik (daq)'),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: TextField(controller: time, decoration: const InputDecoration(labelText: 'Vaqt (HH:MM)')),
                ),
              ]),
              const SizedBox(height: Space.md),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'daily', label: Text('Har kuni')),
                  ButtonSegment(value: 'weekly', label: Text('Hafta kunlari')),
                ],
                selected: {kind},
                onSelectionChanged: (v) => setLocal(() => kind = v.first),
              ),
              if (kind == 'weekly') ...[
                const SizedBox(height: Space.md),
                Wrap(spacing: Space.sm, children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(_dayNames[d]),
                      selected: days.contains(d),
                      onSelected: (sel) => setLocal(() => sel ? days.add(d) : days.remove(d)),
                    ),
                ]),
              ],
              const SizedBox(height: Space.lg),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(S.save)),
              const SizedBox(height: Space.sm),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(S.cancel)),
            ]),
          ),
        ),
      ),
    );
    title.dispose();
    duration.dispose();
    time.dispose();
    if (saved != true) return;

    final t = time.text.trim();
    setState(() {
      _edits[key] = {
        'title': title.text.trim(),
        if (int.tryParse(duration.text.trim()) != null) 'durationMin': int.parse(duration.text.trim()),
        'scheduleRule': {
          'kind': kind,
          if (kind == 'weekly') 'days': (days.toList()..sort()),
          if (t.isNotEmpty) 'time': t,
        },
      };
    });
  }

  Future<void> _activate() async {
    setState(() => _busy = true);
    try {
      final extraction = Map<String, dynamic>.from(_data!['extraction'] as Map);
      final actions = (extraction['actions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final include = actions.map((a) => '${a['stableKey']}').where((k) => !_excluded.contains(k)).toList();
      await ref.read(repositoryProvider).activateImport(widget.importId, {
        'includeActionKeys': include,
        'editedActions': _edits.entries
            .where((e) => e.value.isNotEmpty && !_excluded.contains(e.key))
            .map((e) => {'stableKey': e.key, 'fields': e.value})
            .toList(),
        'segmentDecisions': _segmentDecisions.entries
            .map((e) => {
                  'index': e.key,
                  'decision': e.value,
                  if (e.value == 'link_to_action' && _segmentTargets[e.key] != null)
                    'actionKey': _segmentTargets[e.key],
                })
            .toList(),
      });
      if (!mounted) return;
      ref.invalidate(plansProvider);
      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
      ref.invalidate(statsProvider);
      await ref.read(reminderSyncProvider)();
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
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
        title: const Text(S.importReview),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: _error != null
          ? ErrorState(message: S.errorGeneric, hint: _error, onRetry: _load)
          : _data == null
              ? const LoadingState(label: S.importExtracting)
              : _buildBody(t),
      bottomNavigationBar: _data == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(Space.screen),
                child: FilledButton(
                  onPressed: _busy || _data!['status'] != 'review' ? null : _activate,
                  child: Text(_data!['status'] == 'activated' ? 'Faollashtirilgan' : S.importActivate),
                ),
              ),
            ),
    );
  }

  Widget _buildBody(TextTheme t) {
    final extraction = Map<String, dynamic>.from(_data!['extraction'] as Map? ?? {});
    final goal = extraction['goal'] == null ? null : Map<String, dynamic>.from(extraction['goal'] as Map);
    final actions = (extraction['actions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final knowledge = (extraction['knowledge'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final constraints = (extraction['constraints'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final openQuestions = (extraction['openQuestions'] as List? ?? []).map((e) => '$e').toList();
    final unmapped = (_data!['unmapped'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final rawText = '${_data!['rawText'] ?? ''}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl),
      children: [
        if (_data!['provider'] == 'mock')
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: _Notice(text: S.aiMock, icon: Icons.science_outlined),
          ),
        if (_data!['safety'] is Map) ...[
          _Notice(text: 'Sog‘liq ogohlantirishi: ${(_data!['safety'] as Map)['message']}',
              icon: Icons.health_and_safety_outlined, warning: true),
          const SizedBox(height: Space.md),
        ],
        // Birinchi navbatda hal qilinishi zarur noaniqliklar.
        if (openQuestions.isNotEmpty) ...[
          _Notice(text: openQuestions.join('\n'), icon: Icons.help_outline, warning: true),
          const SizedBox(height: Space.md),
        ],
        if (goal != null) ...[
          const SectionTitle('Maqsad'),
          StrideCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${goal['title']}', style: t.titleMedium),
              const SizedBox(height: Space.xs),
              ProvenanceBadge(kind: '${goal['confidence']}'),
            ]),
          ),
          const SizedBox(height: Space.lg),
        ],
        SectionTitle('Amallar (${actions.length})'),
        for (final a in actions) ...[
          StrideCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Checkbox(
                value: !_excluded.contains('${a['stableKey']}'),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _excluded.remove('${a['stableKey']}');
                  } else {
                    _excluded.add('${a['stableKey']}');
                  }
                }),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${_edits[a['stableKey']]?['title'] ?? a['title']}', style: t.bodyLarge),
                  const SizedBox(height: 2),
                  Text(_actionSummary(a), style: t.bodyMedium),
                  const SizedBox(height: Space.xs),
                  Row(children: [
                    ProvenanceBadge(kind: '${a['confidence']}'),
                    const Spacer(),
                    if (_edits[a['stableKey']]?.isNotEmpty == true)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.sm),
                        child: Text(S.edited, style: TextStyle(fontSize: 12, color: context.c.accent)),
                      ),
                    TextButton.icon(
                      onPressed: () => _editAction(a),
                      icon: const Icon(Icons.tune, size: 16),
                      label: const Text(S.edit),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                        minimumSize: const Size(Space.minTarget, Space.minTarget),
                      ),
                    ),
                  ]),
                  if (a['sourceSpan'] != null && rawText.isNotEmpty) ...[
                    const SizedBox(height: Space.sm),
                    _SourceExcerpt(text: rawText, span: Map<String, dynamic>.from(a['sourceSpan'] as Map)),
                  ],
                ]),
              ),
            ]),
          ),
          const SizedBox(height: Space.sm),
        ],
        if (constraints.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          const SectionTitle('Cheklovlar'),
          for (final c in constraints)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Text('• ${c['label']}: ${c['value']}', style: t.bodyLarge),
            ),
        ],
        if (knowledge.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          SectionTitle('${S.knowledge} (${knowledge.length})'),
          for (final k in knowledge)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: StrideCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${k['title']}', style: t.labelLarge),
                  const SizedBox(height: Space.xs),
                  Text('${k['body']}', style: t.bodyMedium),
                ]),
              ),
            ),
        ],
        if (unmapped.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          SectionTitle('${S.unmappedSegments} (${unmapped.length})'),
          Text('Bu parchalar hech qaysi amalga bog‘lanmadi. Nima qilishni tanlang.', style: t.bodyMedium),
          const SizedBox(height: Space.sm),
          for (var i = 0; i < unmapped.length; i++) ...[
            StrideCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${unmapped[i]['text']}', style: t.bodyLarge),
                const SizedBox(height: Space.md),
                Wrap(spacing: Space.sm, children: [
                  for (final opt in const [
                    ('keep_as_knowledge', S.keepAsKnowledge),
                    ('link_to_action', S.linkToAction),
                    ('ignore', S.ignoreSegment),
                  ])
                    ChoiceChip(
                      label: Text(opt.$2),
                      selected: _segmentDecisions[i] == opt.$1,
                      onSelected: (s) => setState(() {
                        if (s) {
                          _segmentDecisions[i] = opt.$1;
                          if (opt.$1 != 'link_to_action') _segmentTargets.remove(i);
                        } else {
                          _segmentDecisions.remove(i);
                          _segmentTargets.remove(i);
                        }
                      }),
                    ),
                ]),
                // Bog'lash uchun aniq amal tanlanadi — aks holda server rad etadi.
                if (_segmentDecisions[i] == 'link_to_action') ...[
                  const SizedBox(height: Space.sm),
                  DropdownButtonFormField<String>(
                    initialValue: _segmentTargets[i],
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: S.linkToAction, isDense: true),
                    items: [
                      for (final act in actions)
                        DropdownMenuItem(
                          value: '${act['stableKey']}',
                          child: Text('${_edits[act['stableKey']]?['title'] ?? act['title']}',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _segmentTargets[i] = v ?? ''),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: Space.sm),
          ],
        ],
        const SizedBox(height: Space.lg),
        DisclosureTile(
          title: 'Asl matn',
          icon: Icons.description_outlined,
          child: Text(rawText, style: t.bodyMedium),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.icon, this.warning = false});
  final String text;
  final IconData icon;
  final bool warning;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
          border: warning ? Border.all(color: context.c.warning) : null,
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: warning ? context.c.warning : context.c.text),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        ]),
      );
}

/// Obyektning asl matndagi joyi.
class _SourceExcerpt extends StatelessWidget {
  const _SourceExcerpt({required this.text, required this.span});
  final String text;
  final Map<String, dynamic> span;

  @override
  Widget build(BuildContext context) {
    final start = (span['start'] as num?)?.toInt() ?? 0;
    final end = (span['end'] as num?)?.toInt() ?? 0;
    if (end <= start || start >= text.length) return const SizedBox.shrink();
    final excerpt = text.substring(start, end.clamp(0, text.length));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Space.sm),
      decoration: BoxDecoration(
        color: context.c.softAccent,
        borderRadius: BorderRadius.circular(Space.radiusSmall),
      ),
      child: Text(
        excerpt.length > 200 ? '${excerpt.substring(0, 200)}…' : excerpt,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    );
  }
}

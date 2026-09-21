import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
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

  Future<void> _activate() async {
    setState(() => _busy = true);
    try {
      final extraction = Map<String, dynamic>.from(_data!['extraction'] as Map);
      final actions = (extraction['actions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final include = actions.map((a) => '${a['stableKey']}').where((k) => !_excluded.contains(k)).toList();
      await ref.read(repositoryProvider).activateImport(widget.importId, {
        'includeActionKeys': include,
        'segmentDecisions': _segmentDecisions.entries
            .map((e) => {'index': e.key, 'decision': e.value})
            .toList(),
      });
      if (!mounted) return;
      ref.invalidate(plansProvider);
      ref.invalidate(todayOccurrencesProvider(ref.read(selectedDateProvider)));
      ref.invalidate(statsProvider);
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
                  Text('${a['title']}', style: t.bodyLarge),
                  const SizedBox(height: 2),
                  Text(S.domainLabel('${a['domain']}'), style: t.bodyMedium),
                  const SizedBox(height: Space.xs),
                  ProvenanceBadge(kind: '${a['confidence']}'),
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
                        } else {
                          _segmentDecisions.remove(i);
                        }
                      }),
                    ),
                ]),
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

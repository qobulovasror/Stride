import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';
import 'ai_context_screen.dart';
import 'proposal_screen.dart';

class AiScreen extends ConsumerStatefulWidget {
  const AiScreen({super.key});

  @override
  ConsumerState<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends ConsumerState<AiScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<({String role, String text, String? proposalId, bool pending, String? id, int? feedback})> _messages = [];
  bool _sending = false;
  String? _error;
  bool _loaded = false;
  List<String> _withheld = const [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadWithheld();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadWithheld() async {
    try {
      final ctx = await ref.read(repositoryProvider).aiContext();
      if (!mounted) return;
      setState(() => _withheld = ((ctx['withheldFromAi'] as List?) ?? const []).map((e) => '$e').toList());
    } on ApiException {
      // offline — banner ko'rsatilmaydi
    }
  }

  Future<void> _loadHistory() async {
    try {
      final r = await ref.read(repositoryProvider).chatHistory();
      final list = (r['messages'] as List).map((e) => Map<String, dynamic>.from(e as Map));
      setState(() {
        _messages
          ..clear()
          ..addAll(list.map((m) => (
                role: '${m['role']}',
                text: '${m['content']}',
                proposalId: m['proposal_id'] as String?,
                pending: false,
                id: m['id'] as String?,
                feedback: m['feedback'] as int?,
              )));
        _loaded = true;
      });
    } on ApiException {
      setState(() => _loaded = true);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _messages.add((role: 'user', text: text, proposalId: null, pending: false, id: null, feedback: null));
      _sending = true;
      _error = null;
    });
    _input.clear();
    try {
      final res = await ref.read(repositoryProvider).chat(text);
      final proposal = res['proposal'] as Map?;
      setState(() {
        _withheld = ((res['withheldFromAi'] as List?) ?? const []).map((e) => '$e').toList();
        // Shoshilinch holatda javob va ogohlantirish bir xil — faqat ogohlantirish ko'rsatiladi.
        if (res['provider'] != 'safety') {
          _messages.add((
            role: 'assistant',
            text: '${res['reply']}',
            proposalId: proposal?['id'] as String?,
            pending: false,
            id: res['messageId'] as String?,
            feedback: null,
          ));
        }
        // Xavf signali (og'riq, jarohat, ovqatlanish): tibbiy yo'naltirish alohida, ajralib turadi.
        final safety = res['safety'] as Map?;
        if (safety != null) {
          _messages.add((role: 'safety', text: '${safety['message']}', proposalId: null, pending: false, id: null, feedback: null));
        }
        if (res['proposalError'] != null) {
          _messages.add((role: 'assistant', text: '${res['proposalError']}', proposalId: null, pending: false, id: null, feedback: null));
        }
      });
      ref.invalidate(pendingProposalsProvider);
    } on ApiException catch (e) {
      // Matn saqlanadi; foydalanuvchi qo'lda davom etishi yoki qayta urinishi mumkin.
      setState(() {
        _error = e.isAiUnavailable || e.status == 503
            ? S.aiUnavailable
            : e.isOffline
                ? '${S.offline}. AI uchun tarmoq kerak.'
                : e.message;
        _input.text = text;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
      _scrollToEnd();
    }
  }

  /// Amershi G15: javob foydali bo'ldimi — bir bosishda, qayta bosish bahoni olib tashlaydi.
  final _rating = <String>{};

  Future<void> _rate(int index, bool helpful) async {
    final m = _messages[index];
    final id = m.id;
    if (id == null || _rating.contains(id)) return; // so'rov davomida qayta bosish e'tiborsiz
    final next = m.feedback == (helpful ? 1 : -1) ? null : (helpful ? 1 : -1);
    void put(int? fb) {
      // Indeks emas, ID bo'yicha: tarix qayta yuklangan bo'lsa ham to'g'ri xabar yangilanadi.
      final i = _messages.indexWhere((x) => x.id == id);
      if (i < 0) return;
      final x = _messages[i];
      _messages[i] = (role: x.role, text: x.text, proposalId: x.proposalId, pending: x.pending, id: x.id, feedback: fb);
    }
    _rating.add(id);
    setState(() => put(next));
    try {
      await ref.read(repositoryProvider).rateMessage(id, next == null ? null : next == 1);
    } on ApiException {
      if (mounted) setState(() => put(m.feedback));
    } finally {
      _rating.remove(id);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final aiStatus = ref.watch(aiStatusProvider);
    final proposals = ref.watch(pendingProposalsProvider);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: context.c.background,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.sm, Space.md),
            child: Row(children: [
              Expanded(child: Text(S.ai, style: t.headlineSmall)),
              IconButton(
                tooltip: S.aiContext,
                constraints: const BoxConstraints(minWidth: Space.minTarget, minHeight: Space.minTarget),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AiContextScreen()),
                ),
                icon: Icon(Icons.manage_accounts_outlined, color: context.c.text),
              ),
            ]),
          ),
          // AI holati: sozlanmagan / demo o'rinbosar / real provayder.
          if (aiStatus.valueOrNull != null && aiStatus.valueOrNull!['note'] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.md),
              child: _Banner(
                icon: aiStatus.valueOrNull!['available'] == true
                    ? Icons.science_outlined
                    : Icons.cloud_off_outlined,
                text: '${aiStatus.valueOrNull!['note']}',
                warning: aiStatus.valueOrNull!['available'] != true,
              ),
            ),
          // Ruxsat berilmagani uchun AI ko'rmayotgan qismlar ochiq ko'rsatiladi.
          if (_withheld.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.md),
              child: StrideCard(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AiContextScreen()),
                ).then((_) => _loadWithheld()),
                child: Row(children: [
                  Icon(Icons.visibility_off_outlined, color: context.c.textSecondary),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(S.aiWithheldTitle, style: t.labelLarge),
                      const SizedBox(height: 2),
                      Text('${_withheld.join(', ')}. ${S.aiWithheldHint}', style: t.bodyMedium),
                    ]),
                  ),
                  Icon(Icons.chevron_right, color: context.c.textSecondary),
                ]),
              ),
            ),
          proposals.maybeWhen(
            data: (list) => list.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.md),
                    child: StrideCard(
                      border: context.c.accent,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => ProposalScreen(proposalId: list.first.id)),
                      ),
                      child: Row(children: [
                        Icon(Icons.inbox_outlined, color: context.c.accent),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${S.proposals}: ${list.length}', style: t.labelLarge),
                            Text(list.first.title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ]),
                        ),
                        Icon(Icons.chevron_right, color: context.c.textSecondary),
                      ]),
                    ),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
          Expanded(
            child: !_loaded
                ? const LoadingState()
                : _messages.isEmpty
                    ? const EmptyState(
                        icon: Icons.forum_outlined,
                        title: 'Savolingizni yozing',
                        body: 'Masalan: "Bu mashq nima uchun kerak?" yoki "Ertaga 15 daqiqa vaqtim bor — kunimni mosla."',
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.md),
                        itemCount: _messages.length,
                        itemBuilder: (context, i) => _Bubble(message: _messages[i], onRate: (h) => _rate(i, h)),
                      ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.sm),
              child: _Banner(icon: Icons.error_outline, text: _error!, warning: true),
            ),
          // Klaviatura ochilganda yozish maydoni yopilmaydi.
          Padding(
            padding: EdgeInsets.fromLTRB(
              Space.screen, Space.sm, Space.screen,
              MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom + Space.sm,
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(hintText: S.aiAsk, isDense: true),
                ),
              ),
              const SizedBox(width: Space.sm),
              SizedBox(
                width: Space.primaryButton,
                height: Space.primaryButton,
                child: FilledButton(
                  onPressed: _sending ? null : _send,
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  child: _sending
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.arrow_upward),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.onRate});
  final ValueChanged<bool> onRate;
  final ({String role, String text, String? proposalId, bool pending, String? id, int? feedback}) message;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';
    if (message.role == 'safety') {
      // Rang bilan birga belgi va sarlavha — faqat rangga tayanmaydi.
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              border: Border.all(color: context.c.danger),
              borderRadius: BorderRadius.circular(Space.radiusSmall),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.health_and_safety_outlined, color: context.c.danger),
              const SizedBox(width: Space.sm),
              Expanded(child: Text('Sog‘liq ogohlantirishi: ${message.text}',
                  style: Theme.of(context).textTheme.bodyLarge)),
            ]),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: isUser ? context.c.softAccent : context.c.surface,
              borderRadius: BorderRadius.circular(Space.radiusSmall),
            ),
            child: Text(message.text, style: Theme.of(context).textTheme.bodyLarge),
          ),
          if (!isUser && message.id != null)
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Foydali',
                isSelected: message.feedback == 1,
                icon: const Icon(Icons.thumb_up_outlined, size: 18),
                selectedIcon: const Icon(Icons.thumb_up, size: 18),
                onPressed: () => onRate(true),
              ),
              IconButton(
                tooltip: 'Foydasiz',
                isSelected: message.feedback == -1,
                icon: const Icon(Icons.thumb_down_outlined, size: 18),
                selectedIcon: const Icon(Icons.thumb_down, size: 18),
                onPressed: () => onRate(false),
              ),
            ]),
          if (message.proposalId != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => ProposalScreen(proposalId: message.proposalId!)),
                ),
                icon: const Icon(Icons.rule, size: 18),
                label: const Text(S.proposalReview),
              ),
            ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.warning = false});
  final IconData icon;
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
          border: warning ? Border.all(color: context.c.warning) : null,
        ),
        child: Row(children: [
          Icon(icon, size: 18, color: warning ? context.c.warning : context.c.text),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        ]),
      );
}

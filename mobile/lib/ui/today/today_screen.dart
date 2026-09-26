import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../domain/models.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../plan/import_review_screen.dart';
import '../plan/import_screen.dart';
import '../plan/manual_plan_screen.dart';
import '../settings/settings_screen.dart';
import '../widgets/common.dart';
import 'action_detail_screen.dart';
import 'adjust_today_sheet.dart';
import 'conflict_sheet.dart';
import 'failed_records_sheet.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = ref.watch(selectedDateProvider);
    final async = ref.watch(todayOccurrencesProvider(date));
    final sync = ref.watch(syncStatusProvider);

    return Scaffold(
      backgroundColor: context.c.background,
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(repositoryProvider).flush();
          ref.invalidate(todayOccurrencesProvider(date));
          ref.invalidate(syncStatusProvider);
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _Header(date: date)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.xl * 2),
              sliver: async.when(
                loading: () => const SliverToBoxAdapter(child: LoadingState()),
                error: (e, _) => SliverToBoxAdapter(
                  child: ErrorState(
                    message: S.errorGeneric,
                    hint: e.toString(),
                    onRetry: () => ref.invalidate(todayOccurrencesProvider(date)),
                  ),
                ),
                data: (items) => _Body(
                  date: date,
                  items: items,
                  pending: sync.valueOrNull?.pending ?? 0,
                  online: sync.valueOrNull?.online ?? true,
                  failed: sync.valueOrNull?.failed ?? 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.date});
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = DateTime.parse(date);
    // Dekorativ hafta qatori yo'q: sana sarlavhada, davr boshqaruvi Rejada.
    final label = DateFormat('d MMMM, EEEE', 'uz').format(d);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.screen, Space.lg, Space.sm, Space.lg),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.today, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 2),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ]),
        ),
        IconButton(
          tooltip: S.settings,
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: Space.minTarget, minHeight: Space.minTarget),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          ),
          icon: Icon(Icons.person_outline, color: context.c.text),
        ),
      ]),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.date, required this.items, required this.pending,
    required this.online, this.failed = 0,
  });
  final String date;
  final List<ActionOccurrence> items;
  final int pending;
  final bool online;
  final int failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingItems = items.where((o) => !o.isRecorded && o.status == 'planned').toList();
    final restItems = items.where((o) => o.status == 'rest').toList();
    final doneItems = items.where((o) => o.isRecorded || (o.status != 'planned' && o.status != 'rest')).toList();
    final conflicts = items.where((o) => o.hasConflict).toList();
    final next = pendingItems.isEmpty ? null : pendingItems.first;
    final later = pendingItems.skip(1).toList();

    return SliverList(
      delegate: SliverChildListDelegate([
        OfflineBanner(pending: pending, online: online),
        if (failed > 0) ...[
          _FailedBanner(date: date, count: failed),
          const SizedBox(height: Space.md),
        ],
        for (final o in conflicts) ...[
          _ConflictBanner(occurrence: o),
          const SizedBox(height: Space.md),
        ],
        if (next == null && restItems.isEmpty && doneItems.isEmpty)
          EmptyState(
            icon: Icons.event_available_outlined,
            title: S.nothingToday,
            body: S.emptyPlanHint,
            // Birinchi foydaga tez yetish: rejani shu yerning o'zidan kiritish.
            action: Column(children: [
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text(S.importPlanCta),
              ),
              const SizedBox(height: Space.sm),
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ManualPlanScreen())),
                child: const Text(S.manualPlanCta),
              ),
              const _SampleButton(),
            ]),
          )
        else if (next != null)
          _NextActionCard(occurrence: next)
        else
          StrideCard(
            child: Row(children: [
              Icon(Icons.check_circle_outline, color: context.c.accent),
              const SizedBox(width: Space.md),
              Expanded(child: Text(S.todayAllDone,
                  style: Theme.of(context).textTheme.bodyLarge)),
            ]),
          ),
        const SizedBox(height: Space.md),
        _AdjustButton(date: date),
        if (later.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          const SectionTitle(S.laterToday),
          for (final o in later) ...[_CompactRow(occurrence: o), const SizedBox(height: Space.sm)],
        ],
        if (restItems.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          const SectionTitle(S.rest),
          for (final o in restItems) ...[_CompactRow(occurrence: o), const SizedBox(height: Space.sm)],
        ],
        if (doneItems.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          _CompletedGroup(items: doneItems),
        ],
      ]),
    );
  }
}

/// Ilova ichidagi namuna rejani import qiladi — foydalanuvchi tekshirib, xohlasa faollashtiradi.
/// Faqat hali birorta reja bo'lmaganda ko'rinadi (haqiqiy reja bilan aralashmasin).
class _SampleButton extends ConsumerStatefulWidget {
  const _SampleButton();

  @override
  ConsumerState<_SampleButton> createState() => _SampleButtonState();
}

class _SampleButtonState extends ConsumerState<_SampleButton> {
  bool _busy = false;

  Future<void> _try() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final content = await rootBundle.loadString('assets/samples/namuna-reja.json');
      final res = await container.read(repositoryProvider).startImport(content, 'application/json', label: 'Namuna reja');
      if (res['duplicate'] == true && res['status'] == 'activated') {
        messenger.showSnackBar(const SnackBar(content: Text('Namuna reja allaqachon faollashtirilgan.')));
        return;
      }
      await nav.push(MaterialPageRoute(builder: (_) => ImportReviewScreen(importId: '${res['importId']}')));
      container.invalidate(plansProvider);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.isOffline ? '${S.offline}. Namuna uchun tarmoq kerak.' : e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text(S.errorGeneric)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPlans = ref.watch(plansProvider).valueOrNull?.isNotEmpty ?? true;
    if (hasPlans) return const SizedBox.shrink();
    return TextButton(onPressed: _busy ? null : _try, child: const Text(S.trySample));
  }
}

class _NextActionCard extends ConsumerWidget {
  const _NextActionCard({required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = occurrence;
    final draftAsync = ref.watch(sessionDraftsProvider);
    final hasDraft = draftAsync.valueOrNull?.any((d) => d.occurrenceId == o.id) ?? false;
    final minimal = ref.watch(minimalChoicesProvider).valueOrNull?[o.id] == o.scheduledDate && o.minimalVariant != null;
    final t = Theme.of(context).textTheme;

    // Tartib: vaqt -> vazifa -> qisqa mazmun -> tafsilot -> boshlash.
    return StrideCard(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.schedule, size: 16, color: context.c.textSecondary),
          const SizedBox(width: Space.xs + 2),
          Expanded(
            child: Text(
              [
                if (o.scheduledTime != null) o.scheduledTime!,
                if (o.durationMin != null) '${o.durationMin} daqiqa',
                S.domainLabel(o.domain),
              ].join(' · '),
              style: t.bodyMedium,
            ),
          ),
        ]),
        const SizedBox(height: Space.sm),
        Text(o.title, style: t.headlineSmall),
        // "Agar–unda" signali vaqt bilan birga ko'rinadi — amal odatga bog'lanadi.
        if (o.cue != null && o.cue!.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          _InlineNote(icon: Icons.link, label: S.cueLabel, text: o.cue!),
        ],
        if (minimal) ...[
          const SizedBox(height: Space.sm),
          _InlineNote(icon: Icons.bolt_outlined, label: S.todayMinimal, text: o.minimalVariant!),
        ],
        if (o.purpose != null) ...[
          const SizedBox(height: Space.sm),
          Text(o.purpose!, style: t.bodyLarge),
        ],
        // Muhim tayyorgarlik/cheklov qo'shimcha tab ichiga yashirilmaydi.
        if (o.preparation != null) ...[
          const SizedBox(height: Space.md),
          _InlineNote(icon: Icons.inventory_2_outlined, label: S.preparation, text: o.preparation!),
        ],
        if (o.constraintNote != null) ...[
          const SizedBox(height: Space.sm),
          _InlineNote(icon: Icons.info_outline, label: S.constraintNote, text: o.constraintNote!),
        ],
        const SizedBox(height: Space.md),
        TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ActionDetailScreen(occurrence: o)),
          ),
          icon: const Icon(Icons.unfold_more, size: 18),
          label: const Text('${S.howLabel} · ${S.whyLabel} · ${S.sourceLabel}'),
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: Space.sm)),
        ),
        const SizedBox(height: Space.md),
        FilledButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ActionDetailScreen(occurrence: o, autoStart: true)),
          ),
          child: Text(hasDraft ? S.continueAction : S.start),
        ),
      ]),
    );
  }
}

class _InlineNote extends StatelessWidget {
  const _InlineNote({required this.icon, required this.label, required this.text});
  final IconData icon;
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: context.c.text),
          const SizedBox(width: Space.sm),
          Expanded(
            child: RichText(
              text: TextSpan(style: Theme.of(context).textTheme.bodyLarge, children: [
                TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: text),
              ]),
            ),
          ),
        ]),
      );
}

class _CompactRow extends StatelessWidget {
  const _CompactRow({required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  Widget build(BuildContext context) {
    final o = occurrence;
    return StrideCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ActionDetailScreen(occurrence: o)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Space.minTarget),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(o.title, style: Theme.of(context).textTheme.bodyLarge),
              Text(
                [
                  o.scheduledTime ?? '—',
                  if (o.durationMin != null) '${o.durationMin} daqiqa',
                  S.domainLabel(o.domain),
                ].join(' · '),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (o.status != 'planned')
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: StatusChip(status: o.status, dense: true),
                ),
            ]),
          ),
          Icon(Icons.chevron_right, color: context.c.textSecondary),
        ]),
      ),
    );
  }
}

class _CompletedGroup extends StatefulWidget {
  const _CompletedGroup({required this.items});
  final List<ActionOccurrence> items;

  @override
  State<_CompletedGroup> createState() => _CompletedGroupState();
}

class _CompletedGroupState extends State<_CompletedGroup> {
  final bool _open = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        DisclosureTile(
          title: '${S.completedToday} (${widget.items.length})',
          icon: Icons.check_circle_outline,
          initiallyOpen: _open,
          child: Column(children: [
            for (final o in widget.items) ...[_CompactRow(occurrence: o), const SizedBox(height: Space.sm)],
          ]),
        ),
      ]);
}

class _AdjustButton extends ConsumerWidget {
  const _AdjustButton({required this.date});
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OutlinedButton(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => AdjustTodaySheet(date: date),
        ),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(Space.minTarget)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.tune, size: 18),
          const SizedBox(width: Space.sm),
          Flexible(child: Text(S.adjustToday)),
        ]),
      );
}

/// Server qabul qilmagan qaydlar yo'qolmaydi — bu yerdan ko'rish va tuzatish mumkin.
class _FailedBanner extends StatelessWidget {
  const _FailedBanner({required this.date, required this.count});
  final String date;
  final int count;

  @override
  Widget build(BuildContext context) => StrideCard(
        border: context.c.warning,
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => FailedRecordsSheet(date: date),
        ),
        child: Row(children: [
          Icon(Icons.report_gmailerrorred_outlined, color: context.c.warning),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${S.failedTitle}: $count', style: Theme.of(context).textTheme.labelLarge),
              Text(S.reviewAndFix, style: Theme.of(context).textTheme.bodyMedium),
            ]),
          ),
          Icon(Icons.chevron_right, color: context.c.textSecondary),
        ]),
      );
}

class _ConflictBanner extends StatelessWidget {
  const _ConflictBanner({required this.occurrence});
  final ActionOccurrence occurrence;

  @override
  Widget build(BuildContext context) => StrideCard(
        border: context.c.warning,
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => ConflictSheet(occurrence: occurrence),
        ),
        child: Row(children: [
          Icon(Icons.warning_amber_outlined, color: context.c.warning),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(S.conflictRecords, style: Theme.of(context).textTheme.labelLarge),
              Text('${occurrence.title} · ${S.chooseRecord}',
                  style: Theme.of(context).textTheme.bodyMedium),
            ]),
          ),
          Icon(Icons.chevron_right, color: context.c.textSecondary),
        ]),
      );
}

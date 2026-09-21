import 'package:flutter/material.dart';
import '../../l10n/strings.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// Holat belgisi rangdan tashqari matn va belgi bilan ham ifodalanadi (WCAG 1.4.1).
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.dense = false});
  final String status;
  final bool dense;

  (IconData, Color) _visual(BuildContext context) {
    final c = context.c;
    return switch (status) {
      'done' => (Icons.check_circle_outline, c.accent),
      'partial' => (Icons.adjust, c.warning),
      'skipped' => (Icons.remove_circle_outline, c.textSecondary),
      'rest' => (Icons.nightlight_outlined, c.textSecondary),
      'moved' => (Icons.event_repeat_outlined, c.textSecondary),
      'no_record' => (Icons.help_outline, c.textSecondary),
      _ => (Icons.schedule, c.textSecondary),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _visual(context);
    final label = S.statusLabel(status);
    return Semantics(
      label: label,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: dense ? Space.sm : Space.md, vertical: Space.xs + 2),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: Space.xs + 2),
          Flexible(
            child: Text(label,
                style: TextStyle(fontSize: 13, color: context.c.text, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}

/// Manba/kelib chiqish ishonchliligi belgisi.
class ProvenanceBadge extends StatelessWidget {
  const ProvenanceBadge({super.key, required this.kind});

  /// from_text · ai_guess · unclear · user
  final String kind;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (kind) {
      'ai_guess' => (S.aiGuess, Icons.auto_awesome_outlined),
      'unclear' => (S.unclear, Icons.help_outline),
      'user' => ('Siz kiritdingiz', Icons.person_outline),
      _ => (S.fromText, Icons.description_outlined),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: context.c.textSecondary),
      const SizedBox(width: Space.xs),
      Text(label, style: TextStyle(fontSize: 12, color: context.c.textSecondary)),
    ]);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.c.textSecondary)),
          ),
          ?trailing,
        ]),
      );
}

class StrideCard extends StatelessWidget {
  const StrideCard({super.key, required this.child, this.padding, this.onTap, this.border});
  final Widget child;
  final EdgeInsets? padding;
  final VoidCallback? onTap;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: context.c.surface,
        borderRadius: BorderRadius.circular(Space.radiusCard),
        border: border == null ? null : Border.all(color: border!, width: 1.5),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Space.radiusCard),
        child: content,
      ),
    );
  }
}

/// Bo'sh holat — mazmunsiz grafik yoki soxta ma'lumot ko'rsatilmaydi.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.body, this.action, this.icon = Icons.inbox_outlined});
  final String title;
  final String? body;
  final Widget? action;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 40, color: context.c.textSecondary),
          const SizedBox(height: Space.md),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          if (body != null) ...[
            const SizedBox(height: Space.sm),
            Text(body!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          ],
          if (action != null) ...[const SizedBox(height: Space.lg), action!],
        ]),
      );
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry, this.hint});
  final String message;
  final String? hint;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.error_outline, size: 40, color: context.c.danger),
          const SizedBox(height: Space.md),
          Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          if (hint != null) ...[
            const SizedBox(height: Space.sm),
            Text(hint!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: Space.lg),
            OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text(S.retry)),
          ],
        ]),
      );
}

/// Offline va navbatdagi qaydlar soni — ekran tepasida doim ko'rinadi.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.pending, required this.online, this.lastSyncedAt});
  final int pending;
  final bool online;
  final DateTime? lastSyncedAt;

  @override
  Widget build(BuildContext context) {
    if (online && pending == 0) return const SizedBox.shrink();
    final text = online
        ? '$pending ${S.pendingCount.toLowerCase()}'
        : pending > 0
            ? '${S.offline} · $pending ${S.pendingCount.toLowerCase()}'
            : '${S.offline} · ${S.offlineHint}';
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: Space.md),
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        decoration: BoxDecoration(
          color: context.c.softAccent,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
        ),
        child: Row(children: [
          Icon(online ? Icons.cloud_upload_outlined : Icons.cloud_off_outlined, size: 18, color: context.c.text),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: context.c.text))),
        ]),
      ),
    );
  }
}

class LoadingState extends StatelessWidget {
  const LoadingState({super.key, this.label = S.loading});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircularProgressIndicator(color: context.c.accent),
            const SizedBox(height: Space.md),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ]),
        ),
      );
}

/// Sarlavha + ochiladigan mazmun. Qanday/Nega/Manba uchun.
class DisclosureTile extends StatefulWidget {
  const DisclosureTile({super.key, required this.title, required this.child, this.icon, this.initiallyOpen = false});
  final String title;
  final Widget child;
  final IconData? icon;
  final bool initiallyOpen;

  @override
  State<DisclosureTile> createState() => _DisclosureTileState();
}

class _DisclosureTileState extends State<DisclosureTile> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        button: true,
        expanded: _open,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(Space.radiusSmall),
          child: Container(
            constraints: const BoxConstraints(minHeight: Space.minTarget),
            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.md),
            child: Row(children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 18, color: context.c.textSecondary),
                const SizedBox(width: Space.sm),
              ],
              Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.labelLarge)),
              Icon(_open ? Icons.expand_less : Icons.expand_more, color: context.c.textSecondary),
            ]),
          ),
        ),
      ),
      if (_open)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.md),
          child: DefaultTextStyle.merge(
            style: Theme.of(context).textTheme.bodyLarge!,
            child: widget.child,
          ),
        ),
    ]);
  }
}

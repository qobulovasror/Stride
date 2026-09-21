import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// AI ishlamasa ham reja yaratish mumkin: to'liq qo'lda oqim.
class ManualPlanScreen extends ConsumerStatefulWidget {
  const ManualPlanScreen({super.key});

  @override
  ConsumerState<ManualPlanScreen> createState() => _ManualPlanScreenState();
}

class _ManualPlanScreenState extends ConsumerState<ManualPlanScreen> {
  final _goal = TextEditingController();
  final _criterion = TextEditingController();
  String _domain = 'exercise';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _goal.dispose();
    _criterion.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_goal.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      await api.post('/v1/plans', {
        'goal': {
          'title': _goal.text.trim(),
          'domain': _domain,
          if (_criterion.text.trim().isNotEmpty) 'outcomeCriterion': _criterion.text.trim(),
        },
        'phases': [
          {
            'stableKey': 'boshlangich',
            'title': 'Boshlang‘ich bosqich',
            'horizon': 'near',
            'status': 'confirmed',
          }
        ],
        'actions': [],
      });
      if (!mounted) return;
      ref.invalidate(plansProvider);
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.isOffline ? '${S.offline}. Reja yaratish uchun tarmoq kerak.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.c.background,
      appBar: AppBar(
        title: const Text(S.manualPlan),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Space.screen, 0, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
          ),
          children: [
            Text('AI ishlamasa ham reja yaratish va tahrirlash mumkin.',
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: Space.lg),
            TextField(controller: _goal, decoration: const InputDecoration(labelText: 'Maqsad nomi')),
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
            TextField(
              controller: _criterion,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Natija mezoni (ixtiyoriy)', alignLabelWithHint: true),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Text(_error!, style: TextStyle(color: context.c.danger)),
            ],
            const SizedBox(height: Space.lg),
            FilledButton(onPressed: _busy ? null : _create, child: const Text(S.save)),
            const SizedBox(height: Space.sm),
            Text('Amallarni rejani ochib qo‘shasiz.', textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

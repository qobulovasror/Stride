import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api_client.dart';
import '../../l10n/strings.dart';
import '../../state/providers.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Namoz jadvali: har SANA uchun alohida vaqt. Bitta kun butun yilga takrorlanmaydi.
/// V1 da tekshirilgan jadval importi va qo'lda tuzatish; avtomatik provayder yo'q.
class PrayerScreen extends ConsumerStatefulWidget {
  const PrayerScreen({super.key});

  @override
  ConsumerState<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends ConsumerState<PrayerScreen> {
  final _city = TextEditingController(text: 'Toshkent');
  final _sourceTitle = TextEditingController();
  final _json = TextEditingController();
  String? _scheduleId;
  String? _message;
  bool _busy = false;

  late Future<Map<String, dynamic>> _future = _loadTimes();

  Future<Map<String, dynamic>> _loadTimes() {
    final today = todayIso();
    final to = isoOf(DateTime.parse(today).add(const Duration(days: 30)));
    return ref.read(repositoryProvider).prayerTimes(today, to);
  }

  @override
  void dispose() {
    _city.dispose();
    _sourceTitle.dispose();
    _json.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final repo = ref.read(repositoryProvider);
      _scheduleId ??= (await repo.createPrayerSchedule({
        'city': _city.text.trim(),
        if (_sourceTitle.text.trim().isNotEmpty) 'sourceTitle': _sourceTitle.text.trim(),
      }))['schedule']['id'] as String;

      final parsed = jsonDecode(_json.text) as List;
      final days = parsed.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final res = await repo.savePrayerTimes({'scheduleId': _scheduleId, 'days': days, 'enteredBy': 'import'});
      setState(() {
        _message = '${res['written']} kunlik jadval saqlandi.';
        _future = _loadTimes();
      });
    } on ApiException catch (e) {
      setState(() => _message = e.message);
    } catch (e) {
      setState(() => _message = 'JSON o‘qilmadi: kutilgan format '
          '[{"on":"2026-09-22","fajr":"05:12","dhuhr":"12:30"}]');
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
        title: const Text(S.prayerSchedule),
        backgroundColor: context.c.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Space.screen, 0, Space.screen, MediaQuery.viewInsetsOf(context).bottom + Space.xl,
          ),
          children: [
            StrideCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Har sana uchun alohida vaqt', style: t.labelLarge),
                const SizedBox(height: Space.xs),
                Text(
                  'Bitta kundagi vaqtlar butun yilga takrorlanmaydi. Ilova diniy hukm yaratmaydi; '
                  'siz tanlagan manba va amallar bilan ishlaydi.',
                  style: t.bodyMedium,
                ),
              ]),
            ),
            const SizedBox(height: Space.lg),
            TextField(controller: _city, decoration: const InputDecoration(labelText: 'Shahar')),
            const SizedBox(height: Space.md),
            TextField(controller: _sourceTitle, decoration: const InputDecoration(labelText: 'Jadval manbasi (ixtiyoriy)')),
            const SizedBox(height: Space.md),
            TextField(
              controller: _json,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Jadval (JSON)',
                hintText: '[{"on":"2026-09-22","fajr":"05:12","dhuhr":"12:30","asr":"16:10","maghrib":"18:35","isha":"19:50"}]',
                alignLabelWithHint: true,
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: Space.md),
              Text(_message!, style: t.bodyMedium),
            ],
            const SizedBox(height: Space.lg),
            FilledButton(onPressed: _busy ? null : _import, child: const Text('Jadvalni saqlash')),
            const SizedBox(height: Space.xl),
            const SectionTitle('Saqlangan kunlar'),
            FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
                if (snap.hasError) return Text('${snap.error}', style: t.bodyMedium);
                final times = (snap.data!['times'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
                if (times.isEmpty) return Text('Hali jadval kiritilmagan.', style: t.bodyMedium);
                return Column(children: [
                  for (final x in times.take(30))
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.xs),
                      child: Row(children: [
                        SizedBox(width: 96, child: Text('${x['on_date']}'.substring(0, 10), style: t.bodyLarge)),
                        Expanded(
                          child: Text(
                            [
                              if (x['fajr'] != null) 'Bomdod ${'${x['fajr']}'.substring(0, 5)}',
                              if (x['dhuhr'] != null) 'Peshin ${'${x['dhuhr']}'.substring(0, 5)}',
                            ].join(' · '),
                            style: t.bodyMedium,
                          ),
                        ),
                      ]),
                    ),
                ]);
              },
            ),
          ],
        ),
      ),
    );
  }
}

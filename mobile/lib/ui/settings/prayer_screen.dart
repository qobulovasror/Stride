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
  // Forma: bitta kun uchun olti vaqt. JSON — ko'p kunlik jadval uchun ixtiyoriy yo'l.
  final _times = {for (final k in prayerKeys) k: TextEditingController()};
  DateTime _day = DateTime.now();
  String _method = prayerMethods.first;
  bool _bulk = false;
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
    for (final c in _times.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validateForm() => validatePrayerTimes({for (final k in prayerKeys) k: _times[k]!.text});

  /// Shahar, manba yoki usul o'zgarsa yangi jadval yoziladi (eskisi noto'g'ri usul bilan qolmasin).
  void _resetSchedule() => _scheduleId = null;

  Future<void> _import() async {
    if (_city.text.trim().isEmpty) {
      setState(() => _message = 'Shaharni kiriting.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final repo = ref.read(repositoryProvider);
      final List<Map<String, dynamic>> days;
      if (_bulk) {
        final parsed = jsonDecode(_json.text) as List;
        days = parsed.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } else {
        final problem = _validateForm();
        if (problem != null) {
          setState(() => _message = problem);
          return;
        }
        days = [
          {
            'on': isoOf(_day),
            for (final k in prayerKeys)
              if (_times[k]!.text.trim().isNotEmpty) k: _times[k]!.text.trim(),
          },
        ];
      }
      _scheduleId ??= (await repo.createPrayerSchedule({
        'city': _city.text.trim(),
        'method': _method,
        if (_sourceTitle.text.trim().isNotEmpty) 'sourceTitle': _sourceTitle.text.trim(),
      }))['schedule']['id'] as String;
      final res = await repo.savePrayerTimes({'scheduleId': _scheduleId, 'days': days, 'enteredBy': _bulk ? 'import' : 'user'});
      setState(() {
        _message = '${res['written']} kunlik jadval saqlandi.';
        _future = _loadTimes();
      });
    } on ApiException catch (e) {
      final dates = (e.detail is Map ? (e.detail as Map)['dates'] : null) as List?;
      setState(() => _message = dates == null ? e.message : '${e.message}: ${dates.join(', ')}');
    } on FormatException {
      setState(() => _message = 'JSON o‘qilmadi: kutilgan format '
          '[{"on":"2026-09-22","fajr":"05:12","dhuhr":"12:30"}]');
    } catch (e) {
      setState(() => _message = _bulk ? 'JSON tuzilishi noto‘g‘ri: har element {"on": "YYYY-MM-DD", ...} bo‘lsin' : S.errorGeneric);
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
            TextField(controller: _city, onChanged: (_) => _resetSchedule(), decoration: const InputDecoration(labelText: 'Shahar')),
            const SizedBox(height: Space.md),
            TextField(controller: _sourceTitle, onChanged: (_) => _resetSchedule(), decoration: const InputDecoration(labelText: 'Jadval manbasi (masalan: muftiyat taqvimi)')),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: const InputDecoration(labelText: 'Hisoblash usuli (manbadagi kabi)'),
              items: [for (final m in prayerMethods) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (v) => setState(() {
                _method = v ?? _method;
                _resetSchedule();
              }),
            ),
            const SizedBox(height: Space.md),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Bitta kun')),
                ButtonSegment(value: true, label: Text('Ko‘p kun (JSON)')),
              ],
              selected: {_bulk},
              onSelectionChanged: (v) => setState(() => _bulk = v.first),
            ),
            const SizedBox(height: Space.md),
            if (!_bulk) ...[
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context, initialDate: _day,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 400)),
                  );
                  if (d != null) setState(() => _day = d);
                },
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text('Sana: ${isoOf(_day)}'),
              ),
              const SizedBox(height: Space.sm),
              Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                for (final k in prayerKeys)
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: _times[k],
                      keyboardType: TextInputType.datetime,
                      decoration: InputDecoration(labelText: prayerLabels[k], hintText: 'HH:MM'),
                    ),
                  ),
              ]),
            ] else
              TextField(
                controller: _json,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Jadval (JSON)',
                  hintText: '[{"on":"2026-09-22","fajr":"05:12","sunrise":"06:35","dhuhr":"12:30","asr":"16:10","maghrib":"18:35","isha":"19:50"}]',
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
                              for (final k in prayerKeys)
                                if (x[k] != null) '${prayerLabels[k]} ${'${x[k]}'.substring(0, 5)}',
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

const prayerKeys = ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha'];
const prayerLabels = {
  'fajr': 'Bomdod', 'sunrise': 'Quyosh', 'dhuhr': 'Peshin', 'asr': 'Asr', 'maghrib': 'Shom', 'isha': 'Xufton',
};

/// Ilova vaqtni o'zi hisoblamaydi: foydalanuvchi manbasidagi usul qayd etiladi.
const prayerMethods = [
  'O‘zbekiston musulmonlari idorasi',
  'Muslim World League',
  'Umm al-Qura (Makka)',
  'Egyptian General Authority',
  'University of Islamic Sciences, Karachi',
  'ISNA (Shimoliy Amerika)',
  'Boshqa',
];

/// Formadagi vaqtlarni tekshiradi: HH:MM va kun ichidagi tartib (server ham tekshiradi).
String? validatePrayerTimes(Map<String, String> input) {
  final re = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
  final filled = [for (final k in prayerKeys) if ((input[k] ?? '').trim().isNotEmpty) (k, input[k]!.trim())];
  if (filled.isEmpty) return 'Kamida bitta vaqtni kiriting.';
  for (final (k, v) in filled) {
    if (!re.hasMatch(v)) return '${prayerLabels[k]}: vaqt HH:MM ko‘rinishida bo‘lsin (masalan 05:12).';
  }
  for (var i = 1; i < filled.length; i++) {
    if (filled[i - 1].$2.compareTo(filled[i].$2) >= 0) {
      return '${prayerLabels[filled[i].$1]} ${prayerLabels[filled[i - 1].$1]} dan keyin bo‘lishi kerak.';
    }
  }
  return null;
}

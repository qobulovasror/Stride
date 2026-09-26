import 'package:flutter/material.dart';
import '../../l10n/privacy.dart';
import '../../theme/theme.dart';
import '../../theme/tokens.dart';

/// GDPR 9(2)(a): aniq, alohida, oldindan belgilanmagan rozilik katakchalari va tibbiy ogohlantirish.
class ConsentForm extends StatelessWidget {
  const ConsentForm({
    super.key,
    required this.specialData,
    required this.age,
    required this.onSpecialData,
    required this.onAge,
  });

  final bool specialData;
  final bool age;
  final ValueChanged<bool> onSpecialData;
  final ValueChanged<bool> onAge;

  static bool complete(bool specialData, bool age) => specialData && age;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: context.c.surface,
          borderRadius: BorderRadius.circular(Space.radiusSmall),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.health_and_safety_outlined, color: context.c.textSecondary),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(medicalDisclaimer, style: t.bodyMedium)),
        ]),
      ),
      const SizedBox(height: Space.sm),
      CheckboxListTile(
        value: specialData,
        onChanged: (v) => onSpecialData(v ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Sog‘liq va diniy ma’lumotlarim rejani kuzatish uchun saqlanishiga roziman'),
      ),
      CheckboxListTile(
        value: age,
        onChanged: (v) => onAge(v ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('16 yoshdan kattaman'),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Maxfiylik siyosati'),
              content: const SingleChildScrollView(child: Text(privacySummary)),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Yopish'))],
            ),
          ),
          child: const Text('Maxfiylik siyosatini o‘qish'),
        ),
      ),
    ]);
  }
}

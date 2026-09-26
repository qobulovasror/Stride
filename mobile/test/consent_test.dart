import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/l10n/privacy.dart';
import 'package:stride/theme/theme.dart';
import 'package:stride/theme/tokens.dart';
import 'package:stride/ui/onboarding/consent_form.dart';

void main() {
  testWidgets('rozilik katakchalari oldindan belgilanmagan, disclaimer ko‘rinadi', (tester) async {
    var special = false, age = false;
    await tester.pumpWidget(MaterialApp(
      home: StrideTheme(
        colors: colorsFor(StridePalette.green, Brightness.light),
        child: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, set) => SingleChildScrollView(
              child: ConsentForm(
                specialData: special, age: age,
                onSpecialData: (v) => set(() => special = v),
                onAge: (v) => set(() => age = v),
              ),
            ),
          ),
        ),
      ),
    ));
    final boxes = tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).toList();
    expect(boxes, hasLength(2));
    expect(boxes.every((b) => b.value == false), isTrue);
    expect(find.textContaining('103'), findsOneWidget);
    expect(ConsentForm.complete(special, age), isFalse);

    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pump();
    expect(ConsentForm.complete(special, age), isFalse, reason: 'bitta katak yetarli emas');
    await tester.tap(find.byType(CheckboxListTile).last);
    await tester.pump();
    expect(ConsentForm.complete(special, age), isTrue);
  });

  test('server bilan bir xil rozilik obyekti', () {
    expect(privacyConsentPayload(), {'privacyVersion': '2026-09-26', 'specialCategoryData': true, 'ageOver16': true});
  });
}

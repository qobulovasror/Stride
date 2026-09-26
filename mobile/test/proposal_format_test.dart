import 'package:flutter_test/flutter_test.dart';
import 'package:stride/ui/ai/proposal_screen.dart';

void main() {
  test('rejadagi miqdor va jadval o‘qiladigan matnga aylanadi', () {
    expect(formatPlanValue({'exercises': [{'name': 'Presс', 'sets': 3, 'reps': 8, 'weightKg': 40}]}), 'Presс 3×8 40 kg');
    expect(formatPlanValue({'meals': [{'name': 'Suli', 'portion': 100, 'unit': 'g'}]}), 'Suli 100 g');
    expect(formatPlanValue({'kind': 'weekly', 'days': [1, 3, 5], 'time': '07:00'}), 'Du, Chor, Ju · 07:00');
    expect(formatPlanValue({'kind': 'daily'}), 'Har kuni');
    expect(formatPlanValue({'minutes': 20}), '20 daqiqa');
    expect(formatPlanValue(null), '—');
    expect(formatPlanValue(30), '30');
  });
}

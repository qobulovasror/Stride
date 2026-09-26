import 'package:flutter_test/flutter_test.dart';
import 'package:stride/ui/settings/prayer_screen.dart';

void main() {
  test('namoz vaqtlari formasi: format va tartib', () {
    expect(validatePrayerTimes({'fajr': '05:12', 'sunrise': '06:35', 'dhuhr': '12:30', 'asr': '16:10', 'maghrib': '18:35', 'isha': '19:50'}), isNull);
    expect(validatePrayerTimes({'fajr': '05:12', 'dhuhr': ''}), isNull);
    expect(validatePrayerTimes({}), contains('Kamida'));
    expect(validatePrayerTimes({'fajr': '5:12'}), contains('HH:MM'));
    expect(validatePrayerTimes({'fajr': '12:30', 'dhuhr': '05:12'}), contains('Peshin'));
  });
}

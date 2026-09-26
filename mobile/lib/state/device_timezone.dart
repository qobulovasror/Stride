import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/timezone.dart' as tz;

/// Qurilmaning IANA vaqt mintaqasi (masalan `Asia/Tashkent`). Aniqlab bo'lmasa `null`:
/// taxmin bilan serverdagi to'g'ri qiymatni bosib yozmaymiz.
/// `GMT+05:00` kabi qo'lda qo'yilgan ofset IANA emas — ham `null`.
Future<String?> deviceTimezone() async {
  try {
    final id = (await FlutterTimezone.getLocalTimezone()).identifier.trim();
    tz.getLocation(id); // tz bazasida bo'lmasa xato — yaroqsiz deb hisoblaymiz
    return id;
  } catch (_) {
    return null;
  }
}

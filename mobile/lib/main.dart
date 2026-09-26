import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app.dart';
import 'data/local_db.dart';
import 'notifications/reminders.dart';
import 'state/providers.dart';
import 'state/settings.dart';
import 'state/clipboard_guard.dart';
import 'state/token_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fon to'liq ekran; tugma va klaviatura tizim paneli ostida qolmaydi.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await initializeDateFormatting('uz');

  final prefs = await SharedPreferences.getInstance();
  final tokens = SecureTokenStore();
  String? token;
  try {
    token = await tokens.readMigrating(prefs);
  } catch (_) {
    // Keystore buzilgan yoki qurilmaga xos xato: oq ekranda qotmasdan qayta kirishni so'raymiz.
    await prefs.remove('token');
    await tokens.delete().catchError((_) {});
  }
  final db = await LocalDb.open();
  await Reminders.instance.init();
  ClipboardGuard.instance.install();

  runApp(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      tokenStoreProvider.overrideWithValue(tokens),
      initialTokenProvider.overrideWithValue(token),
      localDbProvider.overrideWithValue(db),
    ],
    child: const StrideApp(),
  ));
}

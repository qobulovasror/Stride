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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fon to'liq ekran; tugma va klaviatura tizim paneli ostida qolmaydi.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await initializeDateFormatting('uz');

  final prefs = await SharedPreferences.getInstance();
  final db = await LocalDb.open();
  await Reminders.instance.init();

  runApp(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      localDbProvider.overrideWithValue(db),
    ],
    child: const StrideApp(),
  ));
}

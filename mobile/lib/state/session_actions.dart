import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../notifications/reminders.dart';
import 'navigation.dart';
import 'providers.dart';
import 'settings.dart';

/// Lokal sessiyani yakunlaydi: eslatmalar, kesh va token tozalanadi, kirish ekraniga qaytiladi.
Future<void> endLocalSession(WidgetRef ref) async {
  await Reminders.instance.cancelAll();
  await ref.read(localDbProvider).wipe();
  await ref.read(settingsProvider.notifier).setToken(null);
  final builder = signedOutScreen;
  if (builder != null) {
    rootNavigatorKey.currentState?.pushAndRemoveUntil(MaterialPageRoute<void>(builder: builder), (_) => false);
  }
}

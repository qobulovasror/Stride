import 'package:flutter/material.dart';

/// Sessiya tugaganda istalgan ekrandan kirish ekraniga qaytish va xabar ko'rsatish uchun.
final rootNavigatorKey = GlobalKey<NavigatorState>();
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Kirish ekrani quruvchisi `app.dart` da beriladi (state qatlami UI ni import qilmaydi).
WidgetBuilder? signedOutScreen;

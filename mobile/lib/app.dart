import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'state/navigation.dart';
import 'state/settings.dart';
import 'theme/theme.dart';
import 'theme/tokens.dart';
import 'ui/onboarding/welcome_screen.dart';
import 'ui/shell.dart';

class StrideApp extends ConsumerWidget {
  const StrideApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    signedOutScreen = (_) => const WelcomeScreen();
    return MaterialApp(
      title: 'Stride',
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootMessengerKey,
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: buildTheme(settings.palette, Brightness.light),
      darkTheme: buildTheme(settings.palette, Brightness.dark),
      locale: const Locale('uz'),
      supportedLocales: const [Locale('uz'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final brightness = switch (settings.themeMode) {
          ThemeMode.light => Brightness.light,
          ThemeMode.dark => Brightness.dark,
          ThemeMode.system => MediaQuery.platformBrightnessOf(context),
        };
        return StrideTheme(
          colors: colorsFor(settings.palette, brightness),
          child: MediaQuery(
            // Foydalanuvchi tanlovi tizim sozlamasiga qo'shiladi.
            data: MediaQuery.of(context).copyWith(disableAnimations: settings.reduceMotion),
            child: child!,
          ),
        );
      },
      home: settings.signedIn ? const AppShell() : const WelcomeScreen(),
    );
  }
}

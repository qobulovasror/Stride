import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/tokens.dart';
import 'token_store.dart';

class AppSettings {
  const AppSettings({
    required this.baseUrl,
    this.token,
    this.palette = StridePalette.green,
    this.themeMode = ThemeMode.system,
    this.reduceMotion = false,
    this.hapticsEnabled = true,
    this.onboarded = false,
    this.demoMode = false,
  });

  final String baseUrl;
  final String? token;
  final StridePalette palette;
  final ThemeMode themeMode;
  final bool reduceMotion;
  final bool hapticsEnabled;
  final bool onboarded;

  /// Namuna ma'lumot rejimi — haqiqiy qaydlar bilan aralashmaydi.
  final bool demoMode;

  bool get signedIn => token != null && token!.isNotEmpty;

  AppSettings copyWith({
    String? baseUrl,
    String? token,
    bool clearToken = false,
    StridePalette? palette,
    ThemeMode? themeMode,
    bool? reduceMotion,
    bool? hapticsEnabled,
    bool? onboarded,
    bool? demoMode,
  }) =>
      AppSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        token: clearToken ? null : (token ?? this.token),
        palette: palette ?? this.palette,
        themeMode: themeMode ?? this.themeMode,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
        onboarded: onboarded ?? this.onboarded,
        demoMode: demoMode ?? this.demoMode,
      );
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier(this._prefs, super.initial, [TokenStore? tokens]) : _tokens = tokens ?? MemoryTokenStore();
  final SharedPreferences _prefs;
  final TokenStore _tokens;

  static const _kBaseUrl = 'base_url';
  static const _kUserId = 'user_id';
  static const _kPalette = 'palette';
  static const _kThemeMode = 'theme_mode';
  static const _kReduceMotion = 'reduce_motion';
  static const _kHaptics = 'haptics';
  static const _kOnboarded = 'onboarded';
  static const _kDemo = 'demo_mode';

  /// Emulator uchun `10.0.2.2`, haqiqiy telefon uchun kompyuterning LAN IP manzili.
  static const defaultBaseUrl = String.fromEnvironment('STRIDE_API', defaultValue: 'http://10.0.2.2:8787');

  /// Token SharedPreferences dan emas, `TokenStore` dan (main.dart da oldindan o'qiladi).
  static AppSettings load(SharedPreferences p, {String? token}) => AppSettings(
        baseUrl: p.getString(_kBaseUrl) ?? defaultBaseUrl,
        token: token,
        palette: StridePalette.values.firstWhere(
          (e) => e.name == p.getString(_kPalette),
          orElse: () => StridePalette.green,
        ),
        themeMode: ThemeMode.values.firstWhere(
          (e) => e.name == p.getString(_kThemeMode),
          orElse: () => ThemeMode.system,
        ),
        reduceMotion: p.getBool(_kReduceMotion) ?? false,
        hapticsEnabled: p.getBool(_kHaptics) ?? true,
        onboarded: p.getBool(_kOnboarded) ?? false,
        demoMode: p.getBool(_kDemo) ?? false,
      );

  Future<void> setBaseUrl(String v) async {
    await _prefs.setString(_kBaseUrl, v);
    state = state.copyWith(baseUrl: v);
  }

  bool get signedIn => state.signedIn;

  /// Holat darhol (sinxron) yangilanadi: parallel 401 javoblari ikkinchi marta ishlamaydi.
  Future<void> setToken(String? v) async {
    if (v == null) {
      state = state.copyWith(clearToken: true);
      await _tokens.delete();
    } else {
      state = state.copyWith(token: v);
      await _tokens.write(v);
    }
  }

  /// Oxirgi kirgan hisob: boshqa hisob bilan kirilsa, oldingisining lokal ma'lumoti aralashmasin.
  String? get lastUserId => _prefs.getString(_kUserId);
  Future<void> setLastUserId(String id) => _prefs.setString(_kUserId, id);

  Future<void> setPalette(StridePalette v) async {
    await _prefs.setString(_kPalette, v.name);
    state = state.copyWith(palette: v);
  }

  Future<void> setThemeMode(ThemeMode v) async {
    await _prefs.setString(_kThemeMode, v.name);
    state = state.copyWith(themeMode: v);
  }

  Future<void> setReduceMotion(bool v) async {
    await _prefs.setBool(_kReduceMotion, v);
    state = state.copyWith(reduceMotion: v);
  }

  Future<void> setHaptics(bool v) async {
    await _prefs.setBool(_kHaptics, v);
    state = state.copyWith(hapticsEnabled: v);
  }

  Future<void> setOnboarded(bool v) async {
    await _prefs.setBool(_kOnboarded, v);
    state = state.copyWith(onboarded: v);
  }

  Future<void> setDemoMode(bool v) async {
    await _prefs.setBool(_kDemo, v);
    state = state.copyWith(demoMode: v);
  }
}

final sharedPrefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError('main.dart da override qilinadi'));

final tokenStoreProvider = Provider<TokenStore>((_) => MemoryTokenStore());
/// Ishga tushishda xavfsiz xotiradan o'qilgan token (main.dart da override qilinadi).
final initialTokenProvider = Provider<String?>((_) => null);

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  return SettingsNotifier(prefs, SettingsNotifier.load(prefs, token: ref.watch(initialTokenProvider)),
      ref.watch(tokenStoreProvider));
});

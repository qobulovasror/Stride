import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sessiya tokeni saqlanadigan joy. Ilovada Android Keystore, testlarda xotira.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

/// MASVS-STORAGE-1: token SharedPreferences da ochiq matnda emas, Keystore kaliti bilan shifrlanadi.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  static const _key = 'session_token';

  @override
  Future<String?> read() => _s.read(key: _key);
  @override
  Future<void> write(String token) => _s.write(key: _key, value: token);
  @override
  Future<void> delete() => _s.delete(key: _key);

  /// Eski versiyalar tokenni SharedPreferences da saqlagan: bir marta ko'chiriladi va o'chiriladi.
  Future<String?> readMigrating(SharedPreferences prefs) async {
    final legacy = prefs.getString('token');
    if (legacy != null && legacy.isNotEmpty) {
      await write(legacy);
      await prefs.remove('token');
      return legacy;
    }
    return read();
  }
}

class MemoryTokenStore implements TokenStore {
  String? _v;
  @override
  Future<String?> read() async => _v;
  @override
  Future<void> write(String token) async => _v = token;
  @override
  Future<void> delete() async => _v = null;
}

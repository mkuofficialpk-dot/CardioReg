import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const secureStorage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

/// Small settings kept in the Android Keystore-backed storage.
class Prefs {
  static Future<String?> get(String k) => secureStorage.read(key: k);
  static Future<void> set(String k, String? v) =>
      v == null ? secureStorage.delete(key: k) : secureStorage.write(key: k, value: v);

  static Future<DateTime?> lastBackup() async => DateTime.tryParse(await get('last_backup') ?? '');
  static Future<String?> backupPassword() => get('backup_password');
  /// Allowed by default during the testing period; the consultant can block them in Settings › Security.
  static Future<bool> allowScreenshots() async => await get('allow_screenshots') != '0';
}

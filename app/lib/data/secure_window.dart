import 'package:flutter/services.dart';

/// Screenshot / recent-apps protection (FLAG_SECURE), set in MainActivity.kt.
class SecureWindow {
  static const _ch = MethodChannel('cardioreg/secure');
  static Future<void> apply({required bool allowScreenshots}) async {
    try {
      await _ch.invokeMethod('setSecure', !allowScreenshots);
    } catch (_) {
      // Not on Android (tests); nothing to do.
    }
  }
}

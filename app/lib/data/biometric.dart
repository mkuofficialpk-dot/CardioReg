import 'package:local_auth/local_auth.dart';

import '../domain/domain.dart';
import 'prefs.dart';

/// Fingerprint / face unlock per person, on top of (never instead of) their PIN.
class Biometric {
  static final _auth = LocalAuthentication();

  static Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported() && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enabledFor(Person p) async => await Prefs.get('bio_${p.id}') == '1';
  static Future<void> setEnabled(Person p, bool on) => Prefs.set('bio_${p.id}', on ? '1' : null);

  static Future<bool> verify(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
    } catch (_) {
      return false;
    }
  }
}

// Encrypted backup file format. Pure Dart (no Flutter) so it is unit-tested in CI.
//
// File = "CRBK1" | salt (16) | nonce (12) | AES-256-GCM ciphertext | GCM tag (16)
// Key  = PBKDF2-HMAC-SHA256(backup password, salt, 120 000 rounds)
// Plaintext = gzip(JSON snapshot)
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class BackupError implements Exception {
  final String message;
  BackupError(this.message);
  @override
  String toString() => message;
}

class BackupCodec {
  static final _magic = ascii.encode('CRBK1');
  static const rounds = 120000;
  static final _aes = AesGcm.with256bits();

  static Future<SecretKey> _key(String password, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: rounds, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);

  static List<int> _random(int n) {
    final r = Random.secure();
    return List<int>.generate(n, (_) => r.nextInt(256));
  }

  static Future<Uint8List> encode(Map<String, Object?> snapshot, String password) async {
    final salt = _random(16);
    final nonce = _random(12);
    final plain = gzip.encode(utf8.encode(jsonEncode(snapshot)));
    final box = await _aes.encrypt(plain, secretKey: await _key(password, salt), nonce: nonce);
    return Uint8List.fromList([..._magic, ...salt, ...nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  static Future<Map<String, Object?>> decode(List<int> bytes, String password) async {
    if (bytes.length < 5 + 16 + 12 + 16 || !_startsWithMagic(bytes)) {
      throw BackupError('This is not a CardioReg backup file.');
    }
    final salt = bytes.sublist(5, 21);
    final nonce = bytes.sublist(21, 33);
    final ct = bytes.sublist(33, bytes.length - 16);
    final mac = bytes.sublist(bytes.length - 16);
    List<int> plain;
    try {
      plain = await _aes.decrypt(SecretBox(ct, nonce: nonce, mac: Mac(mac)), secretKey: await _key(password, salt));
    } on SecretBoxAuthenticationError {
      throw BackupError('Wrong backup password, or the file is damaged.');
    }
    final j = jsonDecode(utf8.decode(gzip.decode(plain)));
    if (j is! Map || j['app'] != 'CardioReg') throw BackupError('This is not a CardioReg backup file.');
    return j.cast<String, Object?>();
  }

  static bool _startsWithMagic(List<int> b) {
    for (var i = 0; i < _magic.length; i++) {
      if (b[i] != _magic[i]) return false;
    }
    return true;
  }
}

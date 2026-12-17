// Encrypted page file format. Pure Dart (no Flutter, no files) so it is unit-tested in CI.
//
// File = "CRP1" | nonce (12) | AES-256-GCM ciphertext | GCM tag (16)
// The key is 32 random bytes kept in Android's secure storage (see page_vault.dart), never in a file.
// Same algorithm as the app's encrypted backups (data/backup_codec.dart).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class VaultError implements Exception {
  VaultError(this.message);
  final String message;
  @override
  String toString() => message;
}

class VaultCodec {
  VaultCodec(List<int> key) : _key = SecretKey(List<int>.unmodifiable(key)) {
    if (key.length != 32) throw ArgumentError('A page key must be 32 bytes.');
  }

  static final _magic = ascii.encode('CRP1');
  static const _nonceLength = 12, _macLength = 16;
  static final _aes = AesGcm.with256bits();
  final SecretKey _key;

  /// A new random key, for the first start.
  static List<int> newKey() {
    final r = Random.secure();
    return List<int>.generate(32, (_) => r.nextInt(256));
  }

  Future<Uint8List> encrypt(List<int> plain) async {
    final nonce = _aes.newNonce();
    final box = await _aes.encrypt(plain, secretKey: _key, nonce: nonce);
    final out = BytesBuilder(copy: false)
      ..add(_magic)
      ..add(nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return out.takeBytes();
  }

  Future<Uint8List> decrypt(List<int> bytes) async {
    const head = 4 + _nonceLength;
    if (bytes.length < head + _macLength || !_hasMagic(bytes)) {
      throw VaultError('This page file is not readable.');
    }
    final nonce = bytes.sublist(4, head);
    final ct = bytes.sublist(head, bytes.length - _macLength);
    final mac = bytes.sublist(bytes.length - _macLength);
    try {
      final plain = await _aes.decrypt(SecretBox(ct, nonce: nonce, mac: Mac(mac)), secretKey: _key);
      return Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      throw VaultError('This page file is damaged or was made on another tablet.');
    }
  }

  static bool _hasMagic(List<int> b) {
    for (var i = 0; i < _magic.length; i++) {
      if (b[i] != _magic[i]) return false;
    }
    return true;
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:cardioreg/capture/store/vault_codec.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

void main() {
  final photo = utf8.encode('Synthetic page: Hb 11.2 g/dL, creatinine 1.1 mg/dL, patient Test Aslam');

  group('VaultCodec', () {
    test('gives back the same bytes', () async {
      final c = VaultCodec(VaultCodec.newKey());
      expect(await c.decrypt(await c.encrypt(photo)), photo);
    });

    test('the same page encrypts differently each time (fresh nonce)', () async {
      final c = VaultCodec(VaultCodec.newKey());
      expect(await c.encrypt(photo), isNot(await c.encrypt(photo)));
    });

    test('another key cannot open it', () async {
      final bytes = await VaultCodec(VaultCodec.newKey()).encrypt(photo);
      expect(() => VaultCodec(VaultCodec.newKey()).decrypt(bytes), throwsA(isA<VaultError>()));
    });

    test('a changed byte is detected', () async {
      final c = VaultCodec(VaultCodec.newKey());
      final bytes = await c.encrypt(photo);
      bytes[20] ^= 0xFF;
      expect(() => c.decrypt(bytes), throwsA(isA<VaultError>()));
    });

    test('short or foreign files are refused', () async {
      final c = VaultCodec(VaultCodec.newKey());
      expect(() => c.decrypt([1, 2, 3]), throwsA(isA<VaultError>()));
      expect(() => c.decrypt(List<int>.filled(64, 7)), throwsA(isA<VaultError>()));
    });

    test('a key must be 32 bytes', () {
      expect(() => VaultCodec(List<int>.filled(16, 1)), throwsArgumentError);
    });
  });

  group('PageVault', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('vault_test'));
    tearDown(() async => dir.delete(recursive: true));

    test('saves encrypted and reads back', () async {
      final v = await PageVault.open(dir, _MemKeys());
      await v.put('abc-1.orig', photo);
      expect(await v.get('abc-1.orig'), photo);
      final onDisk = await File('${dir.path}/abc-1.orig').readAsBytes();
      expect(latin1.decode(onDisk, allowInvalid: true).contains('Test Aslam'), isFalse);
    });

    test('the key is kept, so pages open after the app restarts', () async {
      final keys = _MemKeys();
      await (await PageVault.open(dir, keys)).put('p1.look', photo);
      final again = await PageVault.open(dir, keys);
      expect(await again.get('p1.look'), photo);
    });

    test('missing file reads as null; delete is safe twice', () async {
      final v = await PageVault.open(dir, _MemKeys());
      expect(await v.get('none.orig'), isNull);
      await v.put('p2.orig', photo);
      await v.delete(['p2.orig']);
      await v.delete(['p2.orig']);
      expect(await v.has('p2.orig'), isFalse);
    });

    test('names that could leave the folder are refused', () async {
      final v = await PageVault.open(dir, _MemKeys());
      for (final bad in ['../x.orig', 'a/b.orig', 'x.txt', '', 'x.orig.part']) {
        expect(() => v.put(bad, photo), throwsArgumentError, reason: bad);
      }
    });

    test('list shows page files and clears half-written ones', () async {
      final v = await PageVault.open(dir, _MemKeys());
      await v.put('p3.orig', photo);
      await File('${dir.path}/p4.orig.part').writeAsBytes([1, 2]);
      expect(await v.list(), {'p3.orig'});
      expect(await File('${dir.path}/p4.orig.part').exists(), isFalse);
    });
  });
}

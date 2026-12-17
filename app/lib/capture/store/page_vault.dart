// Encrypted storage for page photos.
//
// Every page has two files: the untouched original (backup) and the chosen look (what the reader reads).
// Both are AES-256-GCM encrypted (vault_codec.dart). Nothing is ever written to disk unencrypted by this class.
// The folder is private app storage and is not part of CardioReg backups.

import 'dart:io';
import 'dart:typed_data';

import 'vault_codec.dart';

/// Where the vault keeps its key. Implemented with Android secure storage in production, in memory in tests.
abstract interface class VaultKeyStore {
  Future<List<int>?> read();
  Future<void> write(List<int> key);
}

class PageVault {
  PageVault(this._dir, this._codec);

  final Directory _dir;
  final VaultCodec _codec;

  /// Opens (and on first use creates) the vault in [dir], with the key from [keys].
  static Future<PageVault> open(Directory dir, VaultKeyStore keys) async {
    var key = await keys.read();
    if (key == null || key.length != 32) {
      key = VaultCodec.newKey();
      await keys.write(key);
    }
    if (!await dir.exists()) await dir.create(recursive: true);
    return PageVault(dir, VaultCodec(key));
  }

  /// File names come only from page ids (uuid) plus a fixed ending. Anything else is refused, so a bad name can
  /// never reach outside the vault folder.
  static final _safeName = RegExp(r'^[A-Za-z0-9-]{1,64}\.(orig|look)$');

  File _file(String name) {
    if (!_safeName.hasMatch(name)) throw ArgumentError('Not a page file name: $name');
    return File('${_dir.path}${Platform.pathSeparator}$name');
  }

  /// Encrypts and saves. Writes to a temporary name first, then renames, so a crash never leaves half a file.
  Future<void> put(String name, List<int> bytes) async {
    final f = _file(name);
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(await _codec.encrypt(bytes), flush: true);
    await tmp.rename(f.path);
  }

  /// Reads and decrypts. Null when the file is missing.
  Future<Uint8List?> get(String name) async {
    final f = _file(name);
    if (!await f.exists()) return null;
    return _codec.decrypt(await f.readAsBytes());
  }

  Future<bool> has(String name) => _file(name).exists();

  /// Deletes the files; missing files are fine.
  Future<void> delete(Iterable<String> names) async {
    for (final n in names) {
      final f = _file(n);
      if (await f.exists()) await f.delete();
    }
  }

  /// Names of all page files in the vault (for removing files that no page points to).
  Future<Set<String>> list() async {
    if (!await _dir.exists()) return {};
    final out = <String>{};
    await for (final e in _dir.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (name.endsWith('.part')) {
        await e.delete(); // left over from a crash during put()
      } else if (_safeName.hasMatch(name)) {
        out.add(name);
      }
    }
    return out;
  }
}

// Where AIs and their keys are kept. A key is only ever in Android's secure storage (encrypted with a key held by
// the Android Keystore), never in a file, a backup or the log. Everything else is an ordinary settings file.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import '../catalog/ai_directory.dart';
import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import '../model/saved_ai.dart';

abstract interface class SecretStore {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);
}

class DeviceSecretStore implements SecretStore {
  const DeviceSecretStore();
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  @override
  Future<String?> read(String name) => _storage.read(key: name);
  @override
  Future<void> write(String name, String value) => _storage.write(key: name, value: value);
  @override
  Future<void> delete(String name) => _storage.delete(key: name);
}

class AiSettings {
  const AiSettings({this.ais = const [], this.readers = const {}});
  final List<SavedAi> ais;

  /// The AI the user chose for a kind of page. Without one it is automatic.
  final Map<PageKind, String> readers;
}

class AiStore {
  AiStore(this._secrets, this._folder);
  final SecretStore _secrets;
  final Directory _folder;

  File get _settings => File(p.join(_folder.path, 'ai_settings.json'));
  File get _directory => File(p.join(_folder.path, 'ai_directory.json'));
  static String _name(String aiId) => 'ai_key_$aiId';

  Future<String?> key(String aiId) => _secrets.read(_name(aiId));
  Future<void> saveKey(String aiId, String key) => _secrets.write(_name(aiId), key);
  Future<void> eraseKey(String aiId) => _secrets.delete(_name(aiId));

  /// A damaged file counts as "no AI added": the user adds the key again, and nothing else is affected.
  Future<AiSettings> load(AiProvider? Function(String id) builtIn) async {
    try {
      if (!await _settings.exists()) return const AiSettings();
      final j = jsonDecode(await _settings.readAsString()) as Map<String, Object?>;
      return AiSettings(
        ais: [for (final a in j['ais'] as List) SavedAi.fromJson((a as Map).cast(), builtIn)],
        readers: {
          for (final e in (j['readers'] as Map).entries)
            if (PageKind.values.asNameMap()[e.key] case final kind?) kind: e.value as String,
        },
      );
    } catch (e) {
      debugPrint('AI settings could not be read: ${e.runtimeType}');
      return const AiSettings();
    }
  }

  Future<void> save(AiSettings s) => _replace(
      _settings,
      jsonEncode({
        'version': 1,
        'ais': [for (final a in s.ais) a.toJson()],
        'readers': {for (final e in s.readers.entries) e.key.name: e.value},
      }));

  /// The newest downloaded directory, or null.
  Future<String?> directory() async => await _directory.exists() ? _directory.readAsString() : null;
  Future<void> saveDirectory(AiDirectory d) => _replace(_directory, jsonEncode(d.toJson()));

  /// Written beside and then swapped, so a crash never leaves half a file.
  Future<void> _replace(File f, String text) async {
    await f.parent.create(recursive: true);
    final temp = File('${f.path}.new');
    await temp.writeAsString(text, flush: true);
    await temp.rename(f.path);
  }
}

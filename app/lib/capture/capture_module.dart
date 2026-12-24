// The capture module's single entry point.
//
// Rules that keep the module independent:
//  - It is opened lazily, the first time someone uses it, never during app start. If it cannot open, the rest of
//    CardioReg is not affected: the module reports "unavailable" with a reason and its button says so.
//  - It owns its storage (capture.db and the page vault). It never reads or writes the patient records database.
//    Values reach a record only through the app's existing Import review, which the user confirms.
//  - Everything else in the app talks to the module only through this class.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'processing/text_finder.dart';
import 'reading/page_reader.dart';
import 'reading/read_queue.dart';
import 'reading/route_policy.dart';
import 'store/capture_repository.dart';
import 'store/cleanup.dart';
import 'store/page_vault.dart';
import 'store/sql_capture_repository.dart';
import 'store/vault_codec.dart';

enum CaptureStatus { closed, opening, ready, unavailable }

class CaptureModule {
  CaptureModule._();
  static final CaptureModule instance = CaptureModule._();

  CaptureStatus _status = CaptureStatus.closed;
  CaptureStatus get status => _status;

  /// Why the module is unavailable, in plain words for the user. Null when it is not.
  String? get unavailableReason => _reason;
  String? _reason;

  late CaptureRepository _repo;
  late PageVault _vault;
  late ReadQueue _queue;
  Future<bool>? _opening;

  /// Finds the words on a page, on the tablet: to tell print from handwriting, and to cover names and numbers.
  final TextFinder finder = OcrTextFinder();

  /// What reads pages. Set by the app's reading settings (an AI provider behind [PageReader]);
  /// until then nothing is read and sections say a reader is not set up.
  PageReader reader = const NotSetUpReader();

  CaptureRepository get repository {
    _ensureReady();
    return _repo;
  }

  PageVault get vault {
    _ensureReady();
    return _vault;
  }

  /// The background reading queue (one for the whole app).
  ReadQueue get queue {
    _ensureReady();
    return _queue;
  }

  void _ensureReady() {
    if (_status != CaptureStatus.ready) throw StateError('Capture module is not open.');
  }

  /// Opens the module once. Returns true when it is ready. Never throws.
  Future<bool> open() => _opening ??= _open();

  Future<bool> _open() async {
    _status = CaptureStatus.opening;
    try {
      final keys = _SecureKeys();
      final support = await getApplicationSupportDirectory();
      _vault = await PageVault.open(Directory(p.join(support.path, 'capture_pages')), keys.vault);
      _repo = await SqlCaptureRepository.open(
        path: p.join(await getDatabasesPath(), 'capture.db'),
        password: await keys.databasePassword(),
      );
      _queue = ReadQueue(_repo, _vault, () => reader, policy: await _loadPolicy(), finder: finder);
      _status = CaptureStatus.ready;
      unawaited(_cleanupQuietly());
      unawaited(_queue.resume());
      return true;
    } catch (e, st) {
      debugPrint('Capture module could not open: $e\n$st');
      _reason = 'Reading pages is not available right now. Your records are not affected. '
          'Close and reopen CardioReg; if this keeps happening, restart the tablet.';
      _status = CaptureStatus.unavailable;
      _opening = null; // allow a later retry
      return false;
    }
  }

  /// A missing or damaged rules file never stops reading: the built-in copy is used.
  Future<RoutePolicy> _loadPolicy() async {
    try {
      return RoutePolicy.parse(await rootBundle.loadString(RoutePolicy.assetPath));
    } catch (e) {
      debugPrint('Capture: reading rules could not be loaded, using the built-in ones: $e');
      return RoutePolicy.builtIn;
    }
  }

  Future<CleanupResult?> _cleanupQuietly() async {
    try {
      return await Cleanup(_repo, _vault).run();
    } catch (e) {
      debugPrint('Capture cleanup skipped: $e');
      return null;
    }
  }

  /// For tests: use the given storage instead of the device's.
  @visibleForTesting
  void useForTest(CaptureRepository repo, PageVault vault) {
    _repo = repo;
    _vault = vault;
    _queue = ReadQueue(repo, vault, () => reader);
    _status = CaptureStatus.ready;
    _opening = Future.value(true);
  }
}

/// The module's own keys, separate from the records database key.
class _SecureKeys {
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static const _dbKey = 'capture_db_key', _vaultKey = 'capture_vault_key';

  Future<String> databasePassword() async {
    var k = await _storage.read(key: _dbKey);
    if (k == null) {
      k = _encodeKey(VaultCodec.newKey());
      await _storage.write(key: _dbKey, value: k);
    }
    return k;
  }

  VaultKeyStore get vault => _StoredVaultKey(_storage, _vaultKey);
}

class _StoredVaultKey implements VaultKeyStore {
  _StoredVaultKey(this._s, this._name);
  final FlutterSecureStorage _s;
  final String _name;

  @override
  Future<List<int>?> read() async {
    final v = await _s.read(key: _name);
    if (v == null) return null;
    try {
      return _decodeKey(v);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(List<int> key) => _s.write(key: _name, value: _encodeKey(key));
}

String _encodeKey(List<int> key) => base64Url.encode(key);
List<int> _decodeKey(String s) => base64Url.decode(s);

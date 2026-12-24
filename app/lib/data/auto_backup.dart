import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'backup_codec.dart';
import '../domain/repositories.dart';
import 'prefs.dart';

Future<Uint8List> _encodeJob((Map<String, Object?>, String) a) => BackupCodec.encode(a.$1, a.$2);

/// WhatsApp-style automatic backup: the user picks one file location once (Google Drive, usually);
/// after changes CardioReg re-encrypts everything and overwrites that same file. Drive keeps older versions itself.
class AutoBackup extends ChangeNotifier {
  static final i = AutoBackup();
  static const _ch = MethodChannel('cardioreg/backupfile');

  String? uri, name, error;
  DateTime? last;

  /// Bytes of the last saved file.
  int? size;
  bool running = false, dirty = false;
  Timer? _timer;

  bool get on => uri != null;

  late BackupRepository _data;

  Future<void> init(BackupRepository data) async {
    _data = data;
    uri = await Prefs.get('auto_backup_uri');
    name = await Prefs.get('auto_backup_name');
    error = await Prefs.get('auto_backup_error');
    last = await Prefs.lastBackup();
    size = int.tryParse(await Prefs.get('auto_backup_size') ?? '');
    dirty = await Prefs.get('backup_dirty') == '1';
  }

  /// The settings could not be read: say so instead of silently not backing up.
  void startFailed() => error = 'Automatic backup could not start. Close CardioReg and open it again.';

  /// Called after every saved change. Waits for a quiet moment, then backs up.
  void markDirty() {
    if (!dirty || running) Prefs.set('backup_dirty', '1');
    dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 20), run);
  }

  /// Opens Android's file screen once: [existing] picks a backup that is already there, otherwise a new file is made.
  /// Returns the chosen location or null.
  Future<String?> choose({bool existing = false}) =>
      _ch.invokeMethod<String>('choose', {'name': 'CardioReg-auto-backup.crbackup', 'existing': existing});

  /// Reads a chosen file (to restore from it, or to check it before writing over it).
  Future<Uint8List?> read(String location) => _ch.invokeMethod<Uint8List>('read', {'uri': location});

  /// The file's own name, as the place it is kept in gives it.
  Future<String?> nameOf(String location) => _ch.invokeMethod<String>('name', {'uri': location});

  Future<bool> enable(String chosen) async {
    if (uri != null && uri != chosen) await _ch.invokeMethod('release', {'uri': uri});
    uri = chosen;
    name = await nameOf(chosen) ?? 'the chosen file';
    await Prefs.set('auto_backup_uri', uri);
    await Prefs.set('auto_backup_name', name);
    notifyListeners();
    return run(force: true);
  }

  Future<void> disable() async {
    if (uri != null) await _ch.invokeMethod('release', {'uri': uri});
    uri = null;
    name = null;
    error = null;
    await Prefs.set('auto_backup_uri', null);
    await Prefs.set('auto_backup_name', null);
    await Prefs.set('auto_backup_error', null);
    notifyListeners();
  }

  /// Writes the backup if anything changed (or always, with [force]). Returns true on success.
  Future<bool> run({bool force = false}) async {
    if (uri == null || running) return false;
    if (!dirty && !force) return true;
    final pw = await Prefs.backupPassword();
    if (pw == null) return false;
    running = true;
    dirty = false; // a change made while this runs sets it again, and is backed up next
    notifyListeners();
    try {
      final snap = (jsonDecode(jsonEncode(await _data.snapshot())) as Map).cast<String, Object?>();
      final bytes = await compute(_encodeJob, (snap, pw));
      await _ch.invokeMethod('write', {'uri': uri, 'bytes': bytes});
      last = DateTime.now();
      size = bytes.length;
      error = null;
      await Prefs.set('last_backup', last!.toIso8601String());
      await Prefs.set('auto_backup_size', '$size');
      if (!dirty) await Prefs.set('backup_dirty', null);
      await Prefs.set('auto_backup_error', null);
    } on PlatformException catch (e) {
      error = 'Could not save to $name (${e.message ?? e.code}). Choose the location again.';
      await Prefs.set('auto_backup_error', error);
    } catch (e) {
      error = 'Backup failed: $e';
      await Prefs.set('auto_backup_error', error);
    } finally {
      running = false;
      if (error != null) {
        dirty = true;
      } else if (dirty) {
        _timer?.cancel();
        _timer = Timer(const Duration(seconds: 20), run);
      }
      notifyListeners();
    }
    return error == null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/auto_backup.dart';
import '../../data/backup_codec.dart';
import '../../data/prefs.dart';
import '../../domain/domain.dart';

/// A backup file the person chose.
typedef BackupFile = ({String uri, String name, Uint8List bytes});

/// What is inside an opened backup. [missing] records are not here, or are newer in the file.
typedef BackupContents = ({Map<String, Object?> data, int records, int missing, DateTime? made});

/// Saves a file where the person chooses; returns null when they changed their mind.
typedef SaveFile = Future<String?> Function(String name, Uint8List bytes);

Future<String?> _saveWithAndroid(String name, Uint8List bytes) =>
    FilePicker.platform.saveFile(dialogTitle: 'Save CardioReg backup', fileName: name, bytes: bytes);

Future<Map<String, Object?>> _open((Uint8List, String) a) => BackupCodec.decode(a.$1, a.$2);
Future<Uint8List> _close((Map<String, Object?>, String) a) => BackupCodec.encode(a.$1, a.$2);

/// Turning on automatic backup, extra copies, the backup password and restoring. A backup is one encrypted file, kept
/// where the person chooses, usually Google Drive. It opens only with the backup password.
class BackupModel extends ChangeNotifier {
  /// [by] is null on a new device, before anyone is set up.
  BackupModel(this._backups, this._audit, this.by, {AutoBackup? auto, this.saveFile = _saveWithAndroid}) : auto = auto ?? AutoBackup.i {
    this.auto.addListener(_tell);
  }
  final BackupRepository _backups;
  final AuditLog _audit;
  final Person? by;
  final AutoBackup auto;
  final SaveFile saveFile;

  static const shortestPassword = 8;

  /// Null while loading.
  bool? hasPassword;
  DateTime? passwordSet;

  /// What the app is doing now, for example "Opening the backup…".
  String? busy;
  String? error;

  BackupFile? file;
  BackupContents? contents;
  String _filePassword = '';
  bool _closed = false;

  /// Only the consultant decides where the records go, and brings old ones back.
  bool get canManage => by == null || by!.canManageTeam;

  Future<void> load() async {
    hasPassword = await Prefs.backupPassword() != null;
    passwordSet = DateTime.tryParse(await Prefs.get('backup_password_set') ?? '');
    _tell();
  }

  // ------------------------------------------------------------------ password

  static String? passwordProblem(String first, String again) {
    if (first.length < shortestPassword) return 'Use at least $shortestPassword characters.';
    if (first != again) return 'The two passwords are not the same.';
    return null;
  }

  Future<void> _keepPassword(String password) async {
    if (await Prefs.backupPassword() == password) return;
    await Prefs.set('backup_password', password);
    await Prefs.set('backup_password_set', DateTime.now().toIso8601String());
    await load();
  }

  /// The automatic backup is written again at once, so the file opens with the new password only.
  Future<bool> changePassword(String first, String again) async {
    error = passwordProblem(first, again);
    if (error != null) {
      _tell();
      return false;
    }
    await _keepPassword(first);
    if (auto.on) await auto.run(force: true);
    return true;
  }

  // ------------------------------------------------------------------ automatic backup

  /// A new file, in a place the person chooses once. [first] and [again]: the password, when there is none yet.
  Future<bool> turnOn({String first = '', String again = ''}) async {
    final needsPassword = await Prefs.backupPassword() == null;
    error = needsPassword ? passwordProblem(first, again) : null;
    if (error != null) {
      _tell();
      return false;
    }
    return _do('Saving the backup…', 'The backup file could not be made. Try again, or choose another place.', () async {
      final uri = await auto.choose();
      if (uri == null) return false;
      if (needsPassword) await _keepPassword(first);
      return _enable(uri);
    });
  }

  Future<bool> _enable(String uri) async {
    final ok = await auto.enable(uri);
    if (!ok) {
      error = auto.error ?? 'The backup could not be saved. Choose the place again.';
    } else if (by != null) {
      await _audit.add(by!, 'automatic backup on', detail: auto.name);
    }
    return ok;
  }

  Future<void> turnOff() async {
    await auto.disable();
    await _audit.add(by!, 'automatic backup off');
  }

  Future<bool> backUpNow() => auto.run(force: true);

  /// A separate dated file. True when it was saved.
  Future<bool> saveCopy() async {
    final password = await Prefs.backupPassword();
    if (password == null) return false;
    return _do('Making the copy…', 'The copy could not be saved. Try again, or choose another place.', () async {
      final bytes = await compute(_close, (await _backups.snapshot(), password));
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final name = 'CardioReg-backup-${n.year}-${two(n.month)}-${two(n.day)}-${two(n.hour)}${two(n.minute)}.crbackup';
      if (await saveFile(name, bytes) == null) return false;
      await Prefs.set('last_backup', DateTime.now().toIso8601String());
      await _audit.add(by!, 'backup', detail: '${(bytes.length / 1024).toStringAsFixed(0)} KB');
      return true;
    });
  }

  // ------------------------------------------------------------------ restoring

  /// Chooses a backup file. It opens at once when the saved password fits; otherwise the person types the password.
  Future<void> pickFile() => _do('Reading the file…', 'This file could not be read. Try again, or choose another one.', () async {
        final uri = await auto.choose(existing: true);
        if (uri == null) return false;
        final bytes = await auto.read(uri);
        if (bytes == null) throw const FormatException('nothing to read');
        file = (uri: uri, name: await auto.nameOf(uri) ?? 'The chosen file', bytes: bytes);
        contents = null;
        final saved = await Prefs.backupPassword();
        if (saved != null) {
          try {
            await _read(saved);
          } on BackupError {
            // Made with another password: the page asks for it.
          }
        }
        return true;
      });

  Future<bool> openFile(String password) => _do('Opening the backup…', 'This backup could not be opened.', () async {
        await _read(password);
        return true;
      });

  Future<void> _read(String password) async {
    final data = await compute(_open, (file!.bytes, password));
    _filePassword = password;
    contents = (
      data: data,
      records: (data['cases'] as List?)?.length ?? 0,
      missing: await _backups.wouldRestore(data),
      made: DateTime.tryParse('${data['created_at']}')?.toLocal(),
    );
  }

  /// Adds what is missing here; nothing is deleted. Returns (records, people), or null when it failed.
  Future<(int, int)?> bringBack() async {
    (int, int)? back;
    await _do('Bringing the records back…', 'The records could not be brought back. Nothing was changed. Try again.', () async {
      back = await _backups.merge(contents!.data, by);
      // On a new device this becomes the backup password, so that no second one is needed.
      if (await Prefs.backupPassword() == null) await _keepPassword(_filePassword);
      return true;
    });
    return back;
  }

  /// Keeps this same file up to date from now on. Its password stays the backup password.
  Future<bool> useFile() => _do('Saving the backup…', 'Automatic backup could not be turned on. Try again.', () async {
        await _keepPassword(_filePassword);
        return _enable(file!.uri);
      });

  // ------------------------------------------------------------------

  Future<bool> _do(String what, String problem, Future<bool> Function() job) async {
    if (busy != null) return false;
    busy = what;
    error = null;
    _tell();
    try {
      return await job();
    } on BackupError catch (e) {
      error = e.message;
      return false;
    } on PlatformException catch (e) {
      debugPrint('Backup: ${e.code}');
      error = problem;
      return false;
    } catch (e) {
      debugPrint('Backup: ${e.runtimeType}');
      error = problem;
      return false;
    } finally {
      busy = null;
      _tell();
    }
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    auto.removeListener(_tell);
    super.dispose();
  }
}

String backupAge(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 2) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} minutes ago';
  if (d.inHours < 24) return '${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  return '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
}

/// "1.4 MB"
String fileSize(int bytes) =>
    bytes < 1024 * 1024 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

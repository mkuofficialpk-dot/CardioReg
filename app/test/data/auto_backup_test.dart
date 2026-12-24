import 'dart:async';

import 'package:cardioreg/data/auto_backup.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Data implements BackupRepository {
  Future<void> Function()? onSnapshot;
  @override
  Future<Map<String, Object?>> snapshot() async {
    await onSnapshot?.call();
    return {'app': 'CardioReg', 'version': 1, 'cases': []};
  }

  @override
  Future<int> wouldRestore(Map<String, Object?> snapshot) => throw UnimplementedError();
  @override
  Future<(int, int)> merge(Map<String, Object?> snapshot, Person? by) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const file = MethodChannel('cardioreg/backupfile');
  late AutoBackup backup;
  late _Data data;
  var writes = 0;
  Object? writeError;

  setUp(() async {
    writes = 0;
    writeError = null;
    FlutterSecureStorage.setMockInitialValues({'auto_backup_uri': 'u', 'auto_backup_name': 'n', 'backup_password': 'pw 12345678'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(file, (call) async {
      if (call.method != 'write') return null;
      if (writeError != null) throw writeError!;
      writes++;
      return null;
    });
    backup = AutoBackup();
    data = _Data();
    await backup.init(data);
  });
  tearDown(() => backup.dispose());

  Future<String?> saved(String k) => const FlutterSecureStorage().read(key: k);

  test('a change is backed up once', () async {
    backup.markDirty();
    expect(await backup.run(), isTrue);
    expect(await backup.run(), isTrue);
    expect([writes, backup.dirty, await saved('backup_dirty')], [1, false, null]);
  });

  test('a change made while a backup runs waits for the next one', () async {
    backup.markDirty();
    data.onSnapshot = () async => backup.markDirty();
    await backup.run();
    expect([backup.dirty, await saved('backup_dirty')], [true, '1']);
    data.onSnapshot = null;
    await backup.run();
    expect([writes, backup.dirty], [2, false]);
  });

  test('a failed backup is tried again and says so', () async {
    writeError = PlatformException(code: 'gone', message: 'file moved');
    backup.markDirty();
    expect(await backup.run(), isFalse);
    expect([backup.dirty, await saved('backup_dirty')], [true, '1']);
    expect(backup.error, contains('file moved'));
    writeError = null;
    expect(await backup.run(), isTrue);
    expect(backup.error, isNull);
  });
}
